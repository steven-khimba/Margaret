import Foundation
import Observation

struct VoiceScheduleDetails: Decodable, Sendable {
  let scheduledAt: String?
  let timeZone: String
  let durationMinutes: Int?
  enum CodingKeys: String, CodingKey { case scheduledAt, timeZone, durationMinutes }
  var valid: Bool {
    (scheduledAt.map { JobDate.parse($0) != nil } ?? true)
      && TimeZone(identifier: timeZone) != nil
      && (durationMinutes.map { (1...1440).contains($0) } ?? true)
  }
}
extension VoiceScheduleDetails {
  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    guard fields.contains(.scheduledAt), fields.contains(.durationMinutes) else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
        debugDescription: "Planned time and duration must be explicit, including null."))
    }
    scheduledAt = try fields.decodeIfPresent(String.self, forKey: .scheduledAt)
    timeZone = try fields.decode(String.self, forKey: .timeZone)
    durationMinutes = try fields.decodeIfPresent(Int.self, forKey: .durationMinutes)
  }
}
struct VoiceScheduleCall: Sendable {
  let id: String
  let details: VoiceScheduleDetails?
}
struct VoiceScheduleChange: Encodable {
  let customerId: String
  let contextVersion: Int
  let version: Int
  let scheduledAt: String?
  let timeZone: String
  let durationMinutes: Int?
}
extension VoiceScheduleChange {
  enum CodingKeys: String, CodingKey {
    case customerId, contextVersion, version, scheduledAt, timeZone, durationMinutes
  }
  func encode(to encoder: any Encoder) throws {
    var fields = encoder.container(keyedBy: CodingKeys.self)
    try fields.encode(customerId, forKey: .customerId)
    try fields.encode(contextVersion, forKey: .contextVersion)
    try fields.encode(version, forKey: .version)
    try fields.encode(scheduledAt, forKey: .scheduledAt)
    try fields.encode(timeZone, forKey: .timeZone)
    try fields.encode(durationMinutes, forKey: .durationMinutes)
  }
}
struct VoiceScheduleSubmission: Encodable {
  let operation = UUID().uuidString.lowercased()
  let confirmed = true
  let jobId: String
  let change: VoiceScheduleChange
}
extension VoiceWireEvent {
  var scheduleCall: VoiceScheduleCall? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == "prepare_schedule",
      let id = item.callID, !id.isEmpty, id.count <= 256 else { return nil }
    guard let arguments = item.arguments, arguments.utf8.count <= 4096,
      let details = try? JSONDecoder().decode(VoiceScheduleDetails.self, from: Data(arguments.utf8)),
      details.valid else { return VoiceScheduleCall(id: id, details: nil) }
    return VoiceScheduleCall(id: id, details: details)
  }
}

@MainActor @Observable final class VoiceScheduleCoordinator {
  private(set) var pending: VoiceScheduleCall?
  private(set) var jobs: [Job] = []
  private(set) var selected: Job?
  private(set) var loading = false
  private(set) var saving = false
  private(set) var error: String?
  private(set) var attempted = false
  var planned = true
  var date = Date()
  var durationMinutes: Int?
  var zone: String { pending?.details?.timeZone ?? "Europe/Dublin" }
  var canSave: Bool { selected != nil && !loading && !saving }
  private let api: VoiceAPI
  private let transport: any VoiceTransport
  private var context: LearningSelection
  private var submission: VoiceScheduleSubmission?
  private var closed = false
  private var generation = UUID()
  private var seen: Set<String> = []
  init(api: VoiceAPI, transport: any VoiceTransport) {
    self.api = api
    self.transport = transport
    context = api.context
  }
  func bindSavedJob(_ job: Job) {
    guard !closed, pending == nil, job.customerID != nil, job.contextVersion != nil else { return }
    context = .job(job)
  }
  func receive(_ call: VoiceScheduleCall, busy: Bool) {
    guard !closed, seen.insert(call.id).inserted else { return }
    guard let details = call.details else {
      reply(call.id, "invalid_planned_time_nothing_saved")
      return
    }
    guard !busy, pending == nil else { reply(call.id, "busy_reviewing_details"); return }
    pending = call
    selected = nil
    jobs = []
    error = nil
    attempted = false
    submission = nil
    planned = details.scheduledAt != nil
    date = JobDate.parse(details.scheduledAt) ?? Date()
    durationMinutes = details.durationMinutes
  }
  func load() async {
    guard !closed, pending != nil, !attempted else { return }
    generation = UUID()
    let token = generation
    loading = true
    error = nil
    defer { if generation == token { loading = false } }
    do {
      let envelope = try await JSONDecoder().decode(
        Envelope.self, from: api.send("api/bootstrap", "GET", nil))
      guard !closed, generation == token else { return }
      jobs = envelope.jobs.filter {
        !$0.isArchived && (context.customerId == nil || $0.customerID == context.customerId)
          && (context.jobId == nil || ($0.id == context.jobId && $0.contextVersion == context.contextVersion))
      }
      if context.jobId != nil {
        guard let job = jobs.first else { throw PilotError.jobUnavailable }
        await choose(job)
      }
    } catch { if !closed, generation == token { self.error = error.localizedDescription } }
  }
  func choose(_ job: Job) async {
    guard !closed, pending != nil, !attempted, jobs.contains(job),
      let customer = job.customerID, let contextVersion = job.contextVersion else { return }
    generation = UUID()
    let token = generation
    loading = true
    selected = nil
    error = nil
    defer { if generation == token { loading = false } }
    do {
      var query = URLComponents()
      query.queryItems = LearningSelection.job(job).query
      let fresh = try await JSONDecoder().decode(
        Job.self, from: api.send("api/jobs/\(job.id)?\(query.percentEncodedQuery ?? "")", "GET", nil))
      guard !closed, generation == token else { return }
      guard fresh.id == job.id, fresh.customerID == customer, fresh.contextVersion == contextVersion,
        fresh.version != nil, !fresh.isArchived else { throw PilotError.jobUnavailable }
      selected = fresh
      durationMinutes = pending?.details?.durationMinutes ?? fresh.durationMinutes
    } catch { if !closed, generation == token { self.error = error.localizedDescription } }
  }
  func save() async {
    guard !closed, canSave, let pending, let job = selected,
      let customer = job.customerID, let contextVersion = job.contextVersion, let version = job.version
    else { return }
    if submission == nil {
      submission = VoiceScheduleSubmission(jobId: job.id, change: VoiceScheduleChange(
        customerId: customer, contextVersion: contextVersion, version: version,
        scheduledAt: planned ? JobDate.string(date) : nil, timeZone: zone,
        durationMinutes: planned ? durationMinutes : nil))
    }
    guard let submission else { return }
    saving = true
    attempted = true
    error = nil
    defer { saving = false }
    do {
      let saved = try await JSONDecoder().decode(
        Job.self, from: api.send("api/voice/schedule", "POST", submission))
      guard !closed else { return }
      guard saved.id == submission.jobId, saved.customerID == customer,
        saved.contextVersion == contextVersion else { throw PilotError.jobUnavailable }
      self.pending = nil
      reply(pending.id, "planned_time_saved")
    } catch {
      if !closed {
        self.error = "The save couldn’t be confirmed. Retry safely, or check the planned time after the call."
      }
    }
  }
  func cancel() {
    guard !saving, let pending else { return }
    self.pending = nil
    generation = UUID()
    reply(pending.id, attempted ? "save_outcome_unknown_check_planned_time" : "cancelled")
  }
  func close() { closed = true; pending = nil; generation = UUID() }
  private func reply(_ id: String, _ status: String) {
    do { try transport.toolResult(callID: id, output: VoiceToolOutput(status: status)) } catch {
      self.error = "The result could not reach the call. Check the planned time after the call."
    }
  }
  private struct Envelope: Decodable { let jobs: [Job] }
}
