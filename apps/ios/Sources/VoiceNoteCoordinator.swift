import Foundation
import Observation

@MainActor @Observable final class VoiceNoteCoordinator {
  private(set) var pending: VoiceNoteCall?
  private(set) var jobs: [Job] = []
  private(set) var selectedJob: Job?
  private(set) var notes: [VoiceNoteRecord] = []
  private(set) var selectedNote: VoiceNoteRecord?
  private(set) var loading = false
  private(set) var saving = false
  private(set) var error: String?
  private(set) var attempted = false
  var text = ""
  var excludeLearning: Bool
  private let api: VoiceAPI
  private var context: LearningSelection
  private let transport: any VoiceTransport
  private var seen: Set<String> = []
  private var closed = false
  private var generation = UUID()
  private var submission: VoiceNoteSubmission?
  var action: String { pending?.details?.action ?? "add" }
  var title: String {
    action == "archive" ? "Archive note" : action == "update" ? "Update note" : "Add a note"
  }
  var canSave: Bool {
    !loading && !saving && selectedJob != nil
      && (action == "add" || selectedNote != nil)
      && (action == "archive"
        || (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          && text.utf16.count <= 10000))
  }
  init(api: VoiceAPI, transport: any VoiceTransport) {
    self.api = api
    context = api.context
    self.transport = transport
    excludeLearning = api.excludeLearning
  }
  func bindSavedJob(_ job: Job) {
    guard !closed, pending == nil, job.customerID != nil, job.contextVersion != nil else { return }
    context = .job(job)
  }
  func receive(_ call: VoiceNoteCall, busy: Bool) {
    guard !closed, seen.insert(call.id).inserted else { return }
    guard call.details?.valid == true else {
      reply(call.id, status: "invalid_note_details_nothing_saved")
      return
    }
    guard !busy, pending == nil else {
      reply(call.id, status: "busy_reviewing_details")
      return
    }
    pending = call
    text = call.details?.text ?? ""
    error = nil
    selectedJob = nil
    selectedNote = nil
    jobs = []
    notes = []
    attempted = false
    submission = nil
    excludeLearning = api.excludeLearning
  }
  func load() async {
    guard pending != nil, !closed else { return }
    generation = UUID()
    let token = generation
    loading = true
    error = nil
    do {
      let envelope = try await JSONDecoder().decode(
        NoteJobEnvelope.self, from: api.send("api/bootstrap", "GET", nil))
      guard token == generation, !closed else { return }
      jobs = envelope.jobs.filter { job in
        (context.customerId == nil || job.customerID == context.customerId)
          && (context.jobId == nil
            || (job.id == context.jobId && job.contextVersion == context.contextVersion))
      }
      if context.jobId != nil {
        guard let job = jobs.first else { throw PilotError.jobUnavailable }
        await choose(job)
        return
      }
    } catch { if token == generation, !closed { self.error = error.localizedDescription } }
    if token == generation { loading = false }
  }
  func choose(_ job: Job) async {
    guard !attempted, !closed, pending != nil, jobs.contains(job) else { return }
    generation = UUID()
    let token = generation
    selectedJob = nil
    selectedNote = nil
    notes = []
    loading = true
    error = nil
    defer { if token == generation { loading = false } }
    do {
      guard let customer = job.customerID, let version = job.contextVersion else {
        throw PilotError.jobUnavailable
      }
      var query = URLComponents()
      query.queryItems = [
        URLQueryItem(name: "customerId", value: customer),
        URLQueryItem(name: "contextVersion", value: String(version))
      ]
      let detail = try await JSONDecoder().decode(
        NoteJobDetail.self,
        from: api.send("api/jobs/\(job.id)?\(query.percentEncodedQuery ?? "")", "GET", nil))
      guard token == generation, !closed else { return }
      guard detail.customerId == customer, detail.contextVersion == version else {
        throw PilotError.jobUnavailable
      }
      selectedJob = job
      notes = detail.notes.filter { $0.status == "active" }
      if let noteID = pending?.details?.noteId {
        selectedNote = notes.first { $0.id == noteID }
        if selectedNote == nil {
          error = "That note is no longer available here. Choose the intended note below."
        }
      }
    } catch { if token == generation, !closed { self.error = error.localizedDescription } }
  }
  func clearNoteSelection() {
    guard !attempted else { return }
    selectedNote = nil
  }
  func selectNote(_ note: VoiceNoteRecord) {
    guard !attempted, notes.contains(where: { $0.id == note.id && $0.version == note.version })
    else { return }
    selectedNote = note
    error = nil
  }
  func save() async {
    guard !closed, pending != nil, canSave, let job = selectedJob,
      let customer = job.customerID, let version = job.contextVersion
    else { return }
    if submission == nil {
      submission = VoiceNoteSubmission(
        operation: UUID().uuidString.lowercased(),
        change: VoiceNoteChange(
          action: action, jobId: job.id, customerId: customer, contextVersion: version,
          noteId: action == "add" ? nil : selectedNote?.id,
          version: action == "add" ? nil : selectedNote?.version,
          text: action == "archive" ? nil : text,
          excludeLearning: action == "archive" ? nil : excludeLearning))
    }
    guard let submission, let callID = pending?.id else { return }
    saving = true
    attempted = true
    error = nil
    defer { saving = false }
    do {
      let saved = try await JSONDecoder().decode(
        VoiceNoteRecord.self, from: api.send("api/voice/notes", "POST", submission))
      guard !closed else { return }
      reply(
        callID, status: saved.status == "archived" ? "archived" : "saved", noteID: saved.id,
        note: saved)
      pending = nil
    } catch {
      if !closed {
        self.error =
          "The save couldn’t be confirmed. Retry safely, or check the job’s notes after the call."
      }
    }
  }
  func cancel() {
    guard !saving, let pending else { return }
    reply(pending.id, status: attempted ? "save_outcome_unknown_check_notes" : "cancelled")
    self.pending = nil
    generation = UUID()
  }
  func close() {
    closed = true
    pending = nil
    generation = UUID()
  }
  private func reply(
    _ callID: String, status: String, noteID: String? = nil, note: VoiceNoteRecord? = nil
  ) {
    do {
      try transport.toolResult(
        callID: callID, output: VoiceToolOutput(status: status, noteID: noteID, note: note))
    } catch {
      self.error = "The result could not reach the call. Check the job’s notes after the call."
    }
  }
}
private struct NoteJobEnvelope: Decodable { let jobs: [Job] }
private struct NoteJobDetail: Decodable {
  let customerId: String
  let contextVersion: Int
  let notes: [VoiceNoteRecord]
  enum CodingKeys: String, CodingKey {
    case notes
    case customerId = "customer_id"
    case contextVersion = "context_version"
  }
}
