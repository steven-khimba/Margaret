import Foundation
import Observation

@MainActor @Observable final class CallAttachmentCoordinator {
  private(set) var presented = false
  private(set) var jobs: [Job] = []
  private(set) var job: Job?
  private(set) var estimates: [DocumentSummary] = []
  private(set) var files: [CallPickedFile] = []
  private(set) var loading = false
  private(set) var saving = false
  private(set) var importing = false
  private(set) var error: String?
  private(set) var savedNote: SiteNote?
  private(set) var reading: CallAttachmentReading?
  private(set) var delivered = false
  var caption = ""
  var target = "note"
  var onOpen: (() -> Void)?
  var selected: ((Job) -> Void)?
  var queue: ((VoiceDocumentAttachmentBundle) throws -> Void)?
  var estimateChanged: ((CommercialDocument) async -> Void)?
  var canChooseAnotherJob: Bool { api.context.jobId == nil && !editingEstimate && !frozen }
  var canUseEstimates: Bool { api.documents != nil }
  var canSave: Bool {
    job != nil && !files.isEmpty && !loading && !saving && !importing && !delivered && caption.utf16.count <= 10000
  }
  var estimateReady: Bool { queued || writer?.estimate != nil }
  var attempted: Bool { writer != nil }
  var frozen: Bool { attempted || saving }
  var reviewing: Bool { presented || saving || importing }
  var canOpen: Bool { !closed }
  private let api: VoiceAPI
  private let transport: any VoiceTransport
  private var context: LearningSelection
  private var generation = UUID()
  private var writer: CallAttachmentWriter?
  private var analysisOperation = UUID().uuidString.lowercased()
  private var queued = false
  private var closed = false
  private var editingEstimate = false
  init(api: VoiceAPI, transport: any VoiceTransport) {
    self.api = api
    self.transport = transport
    context = api.context
  }
  func bindSavedJob(_ job: Job) { if !presented { context = .job(job) } }
  func open(estimate: CommercialDocument? = nil) {
    guard !closed, !presented else { return }
    if delivered, reading?.status != "ready" {
      delivered = false
      if reading?.status == "unavailable" { analysisOperation = UUID().uuidString.lowercased() }
    }
    if (writer == nil && files.isEmpty) || delivered {
      job = nil
      files = []
      savedNote = nil
      reading = nil
      writer = nil
      caption = ""
      delivered = false
      queued = false
      analysisOperation = UUID().uuidString.lowercased()
      target = estimate?.id ?? "note"
      editingEstimate = estimate != nil
      if let estimate { context = LearningSelection(customerId: estimate.snapshot.context.customerId,
        jobId: estimate.snapshot.context.jobId, contextVersion: estimate.snapshot.context.contextVersion) }
    }
    onOpen?()
    presented = true
  }
  func load() async {
    guard !closed, presented, !attempted else { return }
    generation = UUID()
    let token = generation
    loading = true
    error = nil
    defer { if generation == token { loading = false } }
    do {
      let result = try await JSONDecoder().decode(Envelope.self, from: api.send("api/bootstrap", "GET", nil))
      guard !closed, generation == token else { return }
      jobs = result.jobs.filter { !$0.isArchived && (context.customerId == nil || $0.customerID == context.customerId)
        && (context.jobId == nil || ($0.id == context.jobId && $0.contextVersion == context.contextVersion)) }
      if context.jobId != nil {
        guard let job = jobs.first else { throw PilotError.jobUnavailable }
        await choose(job)
      }
    } catch { if !closed, generation == token { self.error = error.localizedDescription } }
  }
  func choose(_ chosen: Job) async {
    guard !closed, !attempted, jobs.contains(chosen) else { return }
    generation = UUID()
    let token = generation
    loading = true
    job = nil
    estimates = []
    error = nil
    defer { if generation == token { loading = false } }
    do {
      let fresh = try await JSONDecoder().decode(Job.self, from: api.send("api/jobs/" + chosen.id, "GET", nil))
      guard !closed, generation == token else { return }
      guard fresh.id == chosen.id, fresh.customerID == chosen.customerID,
        fresh.contextVersion == chosen.contextVersion, !fresh.isArchived else { throw PilotError.jobUnavailable }
      job = fresh
      if let documents = api.documents {
        let list: EstimateEnvelope = try await documents.request(
          "api/documents", query: LearningSelection.job(fresh).query)
        guard !closed, generation == token else { return }
        estimates = list.documents.filter { $0.kind == "estimate" && $0.status == "draft" }
      }
      if target != "note", target != "next", !estimates.contains(where: { $0.id == target }) {
        target = "note"
      }
    } catch { if !closed, generation == token { self.error = error.localizedDescription } }
  }
  func chooseAnotherJob() async {
    guard canChooseAnotherJob else { return }
    context = api.context
    job = nil
    estimates = []
    await load()
  }
  func add(sourcePhotoID: String? = nil, _ load: () async throws -> LoadedNoteFile) async {
    guard !closed, !frozen, !importing else { return }
    if let sourcePhotoID, files.contains(where: { $0.sourcePhotoID == sourcePhotoID }) { return }
    importing = true
    error = nil
    defer { importing = false }
    do {
      let file = try CallFileLoader.prepare(await load())
      guard !closed else { return }
      let validation = NoteFile(id: UUID().uuidString.lowercased(), name: file.name,
        contentType: file.contentType, byteCount: file.data.count, hash: NoteFile.fingerprint(file.data))
      guard validation.valid else { throw NoteFileFailure.invalid }
      guard files.count < 5, files.reduce(file.data.count, { $0 + $1.file.data.count }) <= NoteFile.limit
      else { throw NoteFileFailure.limit }
      files.append(CallPickedFile(file: file, sourcePhotoID: sourcePhotoID))
    } catch { if !closed { self.error = error.localizedDescription } }
  }
  func remove(_ id: String) { if !frozen { files.removeAll { $0.id == id } } }
  func attachMore() {
    guard !closed, !saving, !importing, savedNote != nil else { return }
    files = []
    savedNote = nil
    reading = nil
    writer = nil
    caption = ""
    delivered = false
    queued = false
    error = nil
    analysisOperation = UUID().uuidString.lowercased()
  }
  func save() async {
    guard !closed, canSave, let job else { return }
    if writer == nil { writer = CallAttachmentWriter(api: api, job: job, files: files, target: target, text: caption) }
    guard let writer else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await writer.saveNote()
      guard !closed else { return }
      savedNote = writer.note
      context = .job(job)
      selected?(job)
      try await includeInEstimate(writer)
      guard !closed else { return }
      await discuss(writer)
    } catch {
      if !closed {
        self.error = savedNote == nil
          ? "The save couldn’t be confirmed. Retry safely with these same files."
          : "The files are saved in the job note. Adding them to the estimate couldn’t be confirmed. Retry safely."
      }
    }
  }
  private func includeInEstimate(_ writer: CallAttachmentWriter) async throws {
    if writer.target == "note" { return }
    let bundle = try await writer.bundle()
    guard !closed else { return }
    if writer.target == "next" {
      if !queued {
        guard let queue else { throw DocumentFailure.incomplete }
        try queue(bundle)
        queued = true
      }
    } else {
      try await writer.saveEstimate(bundle)
      if let estimate = writer.estimate, !closed { await estimateChanged?(estimate) }
    }
  }
  private func discuss(_ writer: CallAttachmentWriter, destination: String? = nil) async {
    guard let note = writer.note, !closed else { return }
    do {
      let result = try await JSONDecoder().decode(CallAttachmentReading.self,
        from: api.send("api/voice/attachments/analyze", "POST", CallAttachmentAnalysisRequest(
          operation: analysisOperation, context: .job(writer.job), noteId: note.id)))
      guard !closed else { return }
      guard result.valid else { throw NoteFileFailure.invalid }
      reading = result
      try sendDiscussion(writer, note: note, result: result, destination: destination)
    } catch {
      guard !closed else { return }
      self.error = "The files are saved. Margaret couldn’t receive their contents yet. Retry to check the reading."
    }
  }
  func discussSavedNote() async {
    guard !closed, !saving, let writer, savedNote != nil else { return }
    saving = true
    defer { saving = false }
    await discuss(writer, destination: "job_note_only_estimate_outcome_unconfirmed")
  }
  private func sendDiscussion(
    _ writer: CallAttachmentWriter, note: SiteNote, result: CallAttachmentReading, destination: String?
  ) throws {
    try transport.attachmentContext(CallAttachmentDiscussion(context: .job(writer.job), noteId: note.id,
      filenames: writer.files.map { $0.file.name },
      destination: destination ?? (writer.target == "note" ? "job_note"
        : writer.target == "next" ? "queued_for_next_estimate" : "saved_estimate"),
      estimateId: writer.estimate?.id, reading: result))
    delivered = true
    presented = false
  }
  func dismiss() { presented = false; generation = UUID() }
  func close() { closed = true; presented = false; files = []; writer = nil; generation = UUID() }
  private struct Envelope: Decodable { let jobs: [Job] }
  private struct EstimateEnvelope: Decodable { let documents: [DocumentSummary] }
}
