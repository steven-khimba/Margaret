import Foundation
import Observation

private struct JobDetail: Decodable {
  let notes: [SiteNote]
  let customerID: String
  let contextVersion: Int
  enum CodingKeys: String, CodingKey {
    case notes
    case customerID = "customer_id"
    case contextVersion = "context_version"
  }
}

@MainActor @Observable final class MargaretStore {
  var jobs: [Job] = []
  var archivedJobs: [Job] = []
  var archiveRevision = 0
  var error: String?
  var loading = false
  private(set) var savingNoteIDs: Set<String> = []
  private(set) var completedNoteSaves: [String: UUID] = [:]
  let weather: JobWeatherStore
  let session: AuthSession
  let memory: WorkspaceMemory
  init(
    session: AuthSession, weatherLookup: WeatherLookup? = nil,
    weatherArtwork: ((WeatherArtworkQuery) async throws -> WeatherArtwork)? = nil
  ) {
    self.session = session
    let api = session.voiceAPI()
    weather = JobWeatherStore(
      lookup: weatherLookup ?? WeatherLookup(fetch: { try await api.weather($0) }),
      artwork: weatherArtwork ?? { try await api.weatherArtwork($0) },
      cacheDirectory: WeatherDeviceCache.location(
        service: session.baseURL?.absoluteString ?? "", user: session.user?.id ?? "",
        business: session.businessID ?? ""))
    memory = WorkspaceMemory(
      fileURL: WorkspaceMemory.location(
        service: session.baseURL?.absoluteString ?? "", user: session.user?.id ?? "",
        business: session.businessID ?? ""))
  }
  var recentJob: Job? { jobs.first { $0.id == memory.lastJobID } }
  var modeDescription: String { "Gmail access is read-only. Accounting is not connected." }
  private struct Workspace: Decodable { let jobs: [Job] }
  func refresh() async {
    let revision = archiveRevision
    loading = true
    error = nil
    defer { loading = false }
    do {
      let workspace: Workspace = try await session.request("api/bootstrap")
      guard archiveRevision == revision else { return }
      jobs = workspace.jobs
    } catch { self.error = error.localizedDescription }
  }
  func createEnquiry(
    customer: String, title: String, site: String, scheduledAt: String? = nil,
    customerId: String? = nil, durationMinutes: Int? = nil
  )
    async throws -> Job {
    let draft = EnquiryDraft(
      customer: customer, title: title, site: site,
      scheduledAt: scheduledAt, durationMinutes: durationMinutes, customerId: customerId)
    let legacy = try session.existingSaveKey(path: "api/jobs", body: EnquirySubmission(draft))
    let pending = try memory.beginEnquiry(draft, operation: legacy ?? UUID().uuidString)
    try session.retireLegacySaveKey(pending.operation)
    do {
      let job: Job = try await session.request(
        "api/jobs", method: "POST",
        body: EnquirySubmission(pending.draft), key: pending.operation)
      try memory.finishEnquiry(pending, jobID: job.id)
      jobs.removeAll { $0.id == job.id }
      jobs.insert(job, at: 0)
      return job
    } catch let error as SaveRequestRejection {
      try memory.rejectEnquiry()
      throw error
    }
  }
  func restorePendingEnquiry() throws {
    guard memory.pendingEnquiry == nil,
      let operation = try session.existingSaveKey(
        path: "api/jobs", body: EnquirySubmission(memory.enquiry))
    else { return }
    _ = try memory.beginEnquiry(memory.enquiry, operation: operation)
    try session.retireLegacySaveKey(operation)
  }
  func notes(job: Job) async throws -> [SiteNote] {
    guard let customerID = job.customerID, let version = job.contextVersion else {
      throw PilotError.jobUnavailable
    }
    let detail: JobDetail = try await session.request(
      "api/jobs/" + job.id, query: LearningSelection.job(job).query)
    guard detail.customerID == customerID && detail.contextVersion == version else {
      throw PilotError.jobUnavailable
    }
    return detail.notes
  }
  func saveSchedule(job: Job, date: Date?, durationMinutes: Int? = nil) async throws {
    guard let customerID = job.customerID, let contextVersion = job.contextVersion,
      let version = job.version
    else { throw PilotError.jobUnavailable }
    let saved: Job = try await session.request(
      "api/jobs/" + job.id + "/schedule", method: "PATCH",
      body: ScheduleSubmission(
        customerId: customerID, contextVersion: contextVersion, version: version,
        scheduledAt: date.map(JobDate.string), timeZone: job.zone,
        durationMinutes: date == nil ? nil : durationMinutes))
    guard saved.id == job.id, saved.customerID == customerID, saved.contextVersion == contextVersion
    else { throw PilotError.jobUnavailable }
    if let index = jobs.firstIndex(where: { $0.id == job.id }),
      jobs[index].customerID == customerID, jobs[index].contextVersion == contextVersion,
      (jobs[index].version ?? 0) <= (saved.version ?? 0) {
      weather.invalidate(jobID: job.id)
      jobs[index] = saved
    }
  }
  func saveAddress(job: Job, site: String) async throws {
    guard let customerID = job.customerID, let contextVersion = job.contextVersion,
      let version = job.version
    else { throw PilotError.jobUnavailable }
    let saved: Job = try await session.request(
      "api/jobs/" + job.id + "/address", method: "PATCH",
      body: AddressSubmission(
        customerId: customerID, contextVersion: contextVersion,
        version: version, site: site))
    guard saved.id == job.id, saved.customerID == customerID,
      saved.contextVersion == contextVersion
    else { throw PilotError.jobUnavailable }
    if let index = jobs.firstIndex(where: { $0.id == job.id }),
      jobs[index].customerID == customerID, jobs[index].contextVersion == contextVersion,
      (jobs[index].version ?? 0) <= (saved.version ?? 0) {
      weather.invalidate(jobID: job.id)
      jobs[index] = saved
    }
  }
  func saveNote(jobID: String, text: String, excludeLearning: Bool? = nil) async throws -> SiteNote {
    let workspace = memory
    guard savingNoteIDs.insert(jobID).inserted else { throw SessionError.request }
    defer { savingNoteIDs.remove(jobID) }
    try restorePendingNote(jobID: jobID)
    let existing = workspace.pendingNote(jobID: jobID)
    guard
      let context = existing.map({
        NoteDraftContext(customerId: $0.input.customerId, contextVersion: $0.input.contextVersion)
      }) ?? workspace.noteContext(jobID: jobID)
    else { throw NoteDraftError.unbound }
    if let job = jobs.first(where: { $0.id == jobID }),
      job.customerID != context.customerId || job.contextVersion != context.contextVersion {
      try workspace.rejectNote(jobID: jobID)
      throw NoteDraftError.customerChanged
    }
    if existing == nil, let excludeLearning {
      workspace.setNoteExclusion(jobID: jobID, excluded: excludeLearning)
    }
    let input = NoteSubmission(
      attachments: workspace.attachments(jobID: jobID).isEmpty
        ? nil : workspace.attachments(jobID: jobID),
      text: text, excludeLearning: workspace.noteExclusion(jobID: jobID),
      customerId: context.customerId, contextVersion: context.contextVersion)
    let wire = try NoteWireSubmission(existing?.input ?? input, memory: workspace)
    let pending = try workspace.beginNote(jobID: jobID, input: input, operation: UUID().uuidString)
    try session.retireLegacySaveKey(pending.operation)
    do {
      let note: SiteNote = try await session.request(
        "api/jobs/" + jobID + "/notes",
        method: "POST", body: wire,
        key: pending.operation)
      if pending.input.attachments != nil { try NoteFile.validateSaved(note, input: pending.input) }
      guard memory === workspace else { throw CancellationError() }
      try workspace.finishNote(jobID: jobID, pending: pending)
      completedNoteSaves[jobID] = UUID()
      return note
    } catch let error as SaveRequestRejection {
      try workspace.rejectNote(jobID: jobID)
      throw error
    }
  }
  func restorePendingNote(jobID: String) throws {
    guard memory.pendingNote(jobID: jobID) == nil, let text = memory.notes[jobID],
      let context = memory.noteContext(jobID: jobID)
    else { return }
    var candidates: [(NoteSubmission, String)] = []
    for excluded in [true, false] {
      let input = NoteSubmission(
        text: text, excludeLearning: excluded,
        customerId: context.customerId, contextVersion: context.contextVersion)
      if let key = try session.existingSaveKey(path: "api/jobs/" + jobID + "/notes", body: input) {
        candidates.append((input, key))
      }
    }
    guard candidates.count <= 1 else { throw DraftSaveError.multiplePendingNotes }
    if let (input, key) = candidates.first {
      memory.setNoteExclusion(jobID: jobID, excluded: input.excludeLearning)
      _ = try memory.beginNote(jobID: jobID, input: input, operation: key)
      try session.retireLegacySaveKey(key)
    }
  }
}

private struct AddressSubmission: Encodable {
  let customerId: String
  let contextVersion: Int
  let version: Int
  let site: String
}

private struct ScheduleSubmission: Encodable {
  let customerId: String
  let contextVersion: Int
  let version: Int
  let scheduledAt: String?
  let timeZone: String
  let durationMinutes: Int?
  enum CodingKeys: CodingKey {
    case customerId, contextVersion, version, scheduledAt, timeZone, durationMinutes
  }
  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(customerId, forKey: .customerId)
    try values.encode(contextVersion, forKey: .contextVersion)
    try values.encode(version, forKey: .version)
    try values.encode(scheduledAt, forKey: .scheduledAt)
    try values.encode(timeZone, forKey: .timeZone)
    try values.encode(durationMinutes, forKey: .durationMinutes)
  }
}
