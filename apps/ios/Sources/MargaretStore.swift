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
  let session: AuthSession
  let memory: WorkspaceMemory
  init(session: AuthSession) {
    self.session = session
    memory = WorkspaceMemory(
      fileURL: WorkspaceMemory.location(
        service: session.baseURL?.absoluteString ?? "", user: session.user?.id ?? "",
        business: session.businessID ?? ""))
  }
  var recentJob: Job? { jobs.first { $0.id == memory.lastJobID } }
  var modeDescription: String { "Email integrations and accounting are not connected." }
  private struct Workspace: Decodable { let jobs: [Job] }
  func refresh() async {
    loading = true
    error = nil
    defer { loading = false }
    do {
      let workspace: Workspace = try await session.request("api/bootstrap")
      jobs = workspace.jobs
    } catch { self.error = error.localizedDescription }
  }
  func createEnquiry(customer: String, title: String, site: String, customerId: String? = nil)
    async throws -> Job {
    var body = ["customer": customer, "title": title, "site": site, "trade": "painting"]
    if let customerId { body["customerId"] = customerId }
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
