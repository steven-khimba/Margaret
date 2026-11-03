import Foundation
import Observation

/// Owns one tool's immutable save attempt, so a retry cannot create a second draft.
@MainActor @Observable final class VoiceDocumentDraft {
  let workspace: DocumentWorkspace
  private let context: LearningSelection
  private let details: VoiceDocumentDetails
  private let attachments: VoiceDocumentAttachmentBundle?
  private(set) var jobs: [Job] = []
  private(set) var editor: DocumentEditorItem?
  private(set) var document: CommercialDocument?
  private(set) var reviewKey: String?
  private(set) var visibleReviewKey: String?
  func appeared(key: String?) {
    guard let key, key == reviewKey, visibleReviewKey != key, pdf != nil else { return }
    visibleReviewKey = key
    reported?("draft_saved_pdf_displayed")
  }
  private(set) var pdf: Data?
  private(set) var error: String?
  private(set) var busy = false
  private(set) var saving = false
  private(set) var loaded = false
  private var attempt: DocumentWrite?
  var needsSaveRetry: Bool { attempt != nil && document == nil && error != nil }
  var didSave: ((CommercialDocument) -> Void)?
  var reported: ((String) -> Void)?

  init(
    workspace: DocumentWorkspace, context: LearningSelection, details: VoiceDocumentDetails,
    attachments: VoiceDocumentAttachmentBundle? = nil
  ) {
    self.workspace = workspace
    self.context = context
    self.details = details
    self.attachments = attachments
  }
  func load() async {
    guard !loaded, !busy else { return }
    busy = true
    error = nil
    do {
      try await workspace.settings()
      let result: VoiceDocumentJobs = try await workspace.api.request("api/bootstrap")
      try Task.checkCancellation()
      jobs = result.jobs.filter { job in
        if let jobID = context.jobId {
          return job.id == jobID && job.customerID == context.customerId
            && job.contextVersion == context.contextVersion
        }
        return context.customerId == nil || job.customerID == context.customerId
      }
      if context.jobId != nil && jobs.isEmpty { throw DocumentFailure.changed }
      loaded = true
      busy = false
      if context.jobId != nil, let job = jobs.first { await choose(job) }
    } catch is CancellationError {
      busy = false
    } catch {
      self.error = error.localizedDescription
      busy = false
    }
  }
  func choose(_ job: Job) async {
    guard !busy, attempt == nil, document == nil, editor == nil else { return }
    do {
      guard jobs.contains(where: { $0.id == job.id }), let profile = workspace.profile else {
        throw DocumentFailure.changed
      }
      var input = DocumentWrite(
        context: try DocumentContext(job: job), profile: profile, notes: details.notes)
      if let attachments, attachments.context == .job(job), details.kind == "estimate" {
        input.attachments = attachments.files
        input.attachmentNames = attachments.filenames
        input.photos = attachments.photos
      }
      input.kind = details.kind
      input.billToAddress = job.site
      input.workDescription = details.workDescription
      input.lines = details.lines.map {
        DocumentLineInput(
          description: $0.description, quantity: $0.quantity ?? "", unitPrice: $0.unitPrice ?? "")
      }
      if input.lines.contains(where: { $0.quantity.isEmpty || $0.unitPrice.isEmpty }) {
        editor = DocumentEditorItem(job: job, input: input)
      } else {
        attempt = input
        await save()
      }
    } catch { self.error = error.localizedDescription }
  }
  func retry() async {
    if document != nil {
      await openPDF()
    } else if attempt != nil {
      await save()
    } else {
      await load()
    }
  }
  func accept(_ saved: CommercialDocument) async {
    document = saved
    didSave?(saved)
    editor = nil
    await openPDF()
  }
  private func save() async {
    guard !busy, document == nil, let attempt else { return }
    busy = true
    saving = true
    error = nil
    do {
      let saved = try await workspace.save(attempt, editing: nil)
      guard (saved.snapshot.attachments?.map(\.input) ?? []) == (attempt.attachments ?? []) else {
        throw DocumentFailure.changed
      }
      document = saved
      didSave?(saved)
      saving = false
      busy = false
      await openPDF()
    } catch {
      saving = false
      busy = false
      // Keep the exact operation and payload even if the HTTP result was lost.
      self.error =
        (error as? DocumentServiceFailure).map {
          (400..<500).contains($0.status)
            ? $0.localizedDescription : "The save could not be confirmed. Retry this draft."
        } ?? "The save could not be confirmed. Retry this draft."
    }
  }
  private func openPDF() async {
    guard !busy, let document else { return }
    busy = true
    error = nil
    reviewKey = nil
    visibleReviewKey = nil
    pdf = nil
    defer { busy = false }
    do {
      pdf = try await workspace.api.pdf("api/documents/\(document.id)/pdf", hash: document.pdfHash)
      reviewKey = UUID().uuidString.lowercased()
    } catch {
      self.error = "Your draft is saved. Its PDF couldn’t open. Try again."
      reported?("draft_saved_pdf_unavailable")
    }
  }
}
private struct VoiceDocumentJobs: Decodable { let jobs: [Job] }
