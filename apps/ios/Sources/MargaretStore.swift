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
  var error: String?
  var loading = false
  private(set) var savingNoteIDs: Set<String> = []
  private(set) var completedNoteSaves: [String: UUID] = [:]
  let weather: JobWeatherStore
  let session: AuthSession
  let memory: WorkspaceMemory
  init(session: AuthSession, weatherLookup: WeatherLookup? = nil) {
    self.session = session
    let api = session.voiceAPI()
    weather = JobWeatherStore(
      lookup: weatherLookup ?? WeatherLookup(fetch: { try await api.weather($0) }))
    memory = WorkspaceMemory(
      fileURL: WorkspaceMemory.location(
        service: session.baseURL?.absoluteString ?? "", user: session.user?.id ?? "",
        business: session.businessID ?? ""))
  }
  var recentJob: Job? { jobs.first { $0.id == memory.lastJobID } }
  var modeDescription: String { "Email integrations and accounting are not connected." }
  private struct Workspace: Decodable { let jobs: [Job] }
  func refresh() async {
    weather.cancel()
    loading = true
    error = nil
    defer { loading = false }
    do {
      let workspace: Workspace = try await session.request("api/bootstrap")
      jobs = workspace.jobs
    } catch { self.error = error.localizedDescription }
  }
  func createEnquiry(
    customer: String, title: String, site: String, scheduledAt: String? = nil,
    customerId: String? = nil
  )
    async throws -> Job {
    var body = ["customer": customer, "title": title, "site": site, "trade": "painting"]
    if let customerId { body["customerId"] = customerId }
    if let scheduledAt {
      body["scheduledAt"] = scheduledAt
      body["timeZone"] = "Europe/Dublin"
    }
    let job: Job = try await session.request("api/jobs", method: "POST", body: body)
    jobs.insert(job, at: 0)
    memory.lastJobID = job.id
    return job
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
  func saveSchedule(job: Job, date: Date?) async throws {
    guard let customerID = job.customerID, let contextVersion = job.contextVersion,
      let version = job.version
    else { throw PilotError.jobUnavailable }
    let saved: Job = try await session.request(
      "api/jobs/" + job.id + "/schedule", method: "PATCH",
      body: ScheduleSubmission(
        customerId: customerID, contextVersion: contextVersion, version: version,
        scheduledAt: date.map(JobDate.string), timeZone: job.zone))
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
  func saveNote(jobID: String, text: String, excludeLearning: Bool = false) async throws -> SiteNote {
    guard savingNoteIDs.insert(jobID).inserted else { throw SessionError.request }
    defer { savingNoteIDs.remove(jobID) }
    guard let context = memory.noteContext(jobID: jobID) else { throw NoteDraftError.unbound }
    if let job = jobs.first(where: { $0.id == jobID }),
      job.customerID != context.customerId || job.contextVersion != context.contextVersion {
      throw NoteDraftError.customerChanged
    }
    let revision = memory.noteRevision(jobID: jobID)
    let note: SiteNote = try await session.request(
      "api/jobs/" + jobID + "/notes", method: "POST",
      body: NoteSubmission(
        text: text, excludeLearning: excludeLearning,
        customerId: context.customerId,
        contextVersion: context.contextVersion))
    memory.clearSavedNote(jobID: jobID, revision: revision)
    completedNoteSaves[jobID] = UUID()
    return note
  }
}

private struct NoteSubmission: Encodable {
  let text: String
  let excludeLearning: Bool
  let customerId: String
  let contextVersion: Int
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
  enum CodingKeys: CodingKey { case customerId, contextVersion, version, scheduledAt, timeZone }
  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(customerId, forKey: .customerId)
    try values.encode(contextVersion, forKey: .contextVersion)
    try values.encode(version, forKey: .version)
    try values.encode(scheduledAt, forKey: .scheduledAt)
    try values.encode(timeZone, forKey: .timeZone)
  }
}
