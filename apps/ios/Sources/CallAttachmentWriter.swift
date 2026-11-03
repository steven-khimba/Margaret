import Foundation

/// One reviewed batch owns every operation and payload across lost replies.
@MainActor final class CallAttachmentWriter {
  let api: VoiceAPI
  let job: Job
  let files: [CallPickedFile]
  let target: String
  let submission: CallAttachmentSave
  private(set) var note: SiteNote?
  private(set) var estimate: CommercialDocument?
  private var photos: [String: DocumentPhotoInput] = [:]
  private var edit: DocumentEdit?
  private var editing: CommercialDocument?
  init(api: VoiceAPI, job: Job, files: [CallPickedFile], target: String, text: String) {
    self.api = api
    self.job = job
    self.files = files
    self.target = target
    submission = CallAttachmentSave(context: .job(job), text: text,
      excludeLearning: api.excludeLearning, files: files.map(\.upload))
  }
  func saveNote() async throws {
    if note != nil { return }
    let saved = try await JSONDecoder().decode(SiteNote.self,
      from: api.send("api/voice/attachments", "POST", submission))
    let returned = saved.attachments ?? []
    guard returned.count == files.count, Set(returned.map(\.id)).count == files.count,
      saved.body == submission.text.trimmingCharacters(in: .whitespacesAndNewlines)
    else { throw NoteFileFailure.invalid }
    for (file, received) in zip(files, returned) {
      guard received.valid, received.name == file.file.name, received.contentType == file.file.contentType,
        received.byteCount == file.file.data.count, received.hash == NoteFile.fingerprint(file.file.data)
      else { throw NoteFileFailure.invalid }
    }
    note = saved
  }
  func bundle() async throws -> VoiceDocumentAttachmentBundle {
    guard let note, let saved = note.attachments, let documents = api.documents else {
      throw DocumentFailure.incomplete
    }
    let context = try DocumentContext(job: job)
    for file in files where file.file.contentType == "image/jpeg" && photos[file.id] == nil {
      let asset = try await documents.upload(file.file.data, purpose: "photo", context: context, operation: file.id)
      photos[file.id] = DocumentPhotoInput(id: asset.id, caption: "")
    }
    return VoiceDocumentAttachmentBundle(job: job,
      files: saved.map { .init(noteId: note.id, fileId: $0.id) },
      photos: files.compactMap { photos[$0.id] },
      filenames: Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0.name) }))
  }
  func saveEstimate(_ bundle: VoiceDocumentAttachmentBundle) async throws {
    guard let api = api.documents else { throw DocumentFailure.incomplete }
    if edit == nil {
      let current: CommercialDocument = try await api.request("api/documents/" + target)
      guard current.status == "draft", current.snapshot.kind == "estimate",
        current.snapshot.context.jobId == job.id, current.snapshot.context.customerId == job.customerID,
        current.snapshot.context.contextVersion == job.contextVersion else { throw DocumentFailure.changed }
      let profile: DocumentProfile = try await api.request("api/document-profile")
      var input = DocumentWrite(document: current, profile: profile, context: try DocumentContext(job: job))
      input.attachments = (input.attachments ?? []) + bundle.files
      input.photos += bundle.photos
      guard (input.attachments?.count ?? 0) <= 5, input.photos.count <= 6 else { throw NoteFileFailure.limit }
      editing = current
      edit = DocumentEdit(version: current.version, contentHash: current.contentHash, input: input)
    }
    guard let edit, let editing else { throw DocumentFailure.incomplete }
    let result: CommercialDocument = try await api.request("api/documents/" + editing.id, method: "PATCH", body: edit)
    guard result.id == editing.id, result.status == "draft",
      result.snapshot.context.jobId == job.id, result.snapshot.context.customerId == job.customerID,
      result.snapshot.context.contextVersion == job.contextVersion,
      result.version == editing.version + 1,
      result.snapshot.attachments?.map(\.input) == edit.input.attachments,
      result.snapshot.photos.map(\.id) == edit.input.photos.map(\.id) else { throw DocumentFailure.changed }
    estimate = result
  }
}
