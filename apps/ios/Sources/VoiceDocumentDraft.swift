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
  private var revision: (original: CommercialDocument, input: DocumentWrite)?
  private(set) var reloadNeeded = false
  var revisionPending: Bool { revision != nil || reloadNeeded }
  var retryTitle: String {
    if reloadNeeded { return "Reload draft" }
    if revision != nil { return "Retry change" }
    return document == nil ? "Try again" : "Open draft PDF"
  }
  private(set) var vatJob: Job?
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
      reported?("draft_details_unavailable_use_in_call_retry")
    }
  }
  func choose(_ job: Job) async {
    guard !busy, attempt == nil, document == nil, editor == nil else { return }
    do {
      guard jobs.contains(where: { $0.id == job.id }), let profile = workspace.profile else {
        throw DocumentFailure.changed
      }
      if details.requiresVat == true && !profile.canAddVAT {
        vatJob = job
        error = workspace.owner
          ? "You asked for VAT on top. Check your VAT registration and default rate before saving this draft."
          : "You asked for VAT on top. A business owner needs to configure VAT before this draft can be saved."
        reported?("vat_setup_required_nothing_saved")
        return
      }
      vatJob = nil
      error = nil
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
          description: $0.description, quantity: $0.billedQuantity ?? "", unitPrice: $0.unitPrice ?? "")
      }
      if input.lines.contains(where: { $0.quantity.isEmpty || $0.unitPrice.isEmpty }) {
        editor = DocumentEditorItem(job: job, input: input)
      } else {
        attempt = input
        await save()
      }
    } catch {
      self.error = error.localizedDescription
      reported?("draft_details_unavailable_use_in_call_retry")
    }
  }
  func retry() async {
    if reloadNeeded {
      await reloadDraft()
    } else if revision != nil {
      _ = await saveRevision()
    } else if document != nil {
      await openPDF()
    } else if attempt != nil {
      await save()
    } else {
      loaded = false
      await load()
    }
  }
  private func reloadDraft() async {
    guard !busy, let document else { return }
    busy = true
    do {
      let fresh: CommercialDocument = try await workspace.api.request("api/documents/" + document.id)
      let original = document.snapshot.context
      guard fresh.id == document.id, fresh.status == "draft",
        fresh.snapshot.context.customerId == original.customerId, fresh.snapshot.context.jobId == original.jobId,
        fresh.snapshot.context.contextVersion == original.contextVersion else { throw DocumentFailure.changed }
      busy = false
      reloadNeeded = false
      await accept(fresh)
    } catch {
      busy = false
      self.error = error.localizedDescription
    }
  }
  func accept(_ saved: CommercialDocument) async {
    document = saved
    didSave?(saved)
    editor = nil
    await openPDF()
  }
  func revise(_ change: VoiceDraftRevision) async -> String {
    guard !busy, revision == nil, let document, document.status == "draft",
      visibleReviewKey == change.key, pdf != nil,
      let job = jobs.first(where: { $0.id == document.snapshot.context.jobId }),
      job.customerID == document.snapshot.context.customerId,
      job.contextVersion == document.snapshot.context.contextVersion,
      var input = change.apply(to: DocumentWrite(
        document: document, profile: document.snapshot.seller, context: document.snapshot.context))
    else { return "no_matching_pdf_or_valid_line_change" }
    if change.requiresVat == true, input.lines[change.lineNumber - 1].taxBps == 0 {
      input.lines[change.lineNumber - 1].taxBps = nil
      if let profile = workspace.profile { input.profileVersion = profile.version }
    }
    revision = (document, input)
    visibleReviewKey = nil
    reviewKey = nil
    pdf = nil
    if change.requiresVat == true, workspace.profile?.canAddVAT != true {
      vatJob = job
      error = "You asked for VAT on top. A business owner must check the VAT settings before changing this draft."
      return "vat_setup_required_revision_not_saved"
    }
    return await saveRevision()
  }
  private func saveRevision() async -> String {
    guard !busy, vatJob == nil, let revision else { return "busy_reviewing_details" }
    busy = true
    saving = true
    error = nil
    do {
      let saved = try await workspace.save(revision.input, editing: revision.original)
      guard saved.id == revision.original.id, saved.status == "draft",
        saved.version == revision.original.version + 1, saved.snapshot.context == revision.input.context
      else { throw DocumentFailure.changed }
      self.revision = nil
      saving = false
      busy = false
      await accept(saved)
      return pdf == nil ? "draft_saved_pdf_unavailable" : "revision_saved_opening_pdf"
    } catch {
      saving = false
      busy = false
      if let failure = error as? DocumentServiceFailure, (400..<500).contains(failure.status) {
        self.revision = nil
        reloadNeeded = true
        self.error = failure.localizedDescription
        return "revision_rejected_reload_draft_in_call_before_correcting"
      }
      self.error = "The change could not be confirmed. Retry this change."
      return "revision_unconfirmed_check_in_call_retry"
    }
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
      reported?("draft_save_unconfirmed_use_in_call_retry")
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
      pdf = try await workspace.api.pdf("api/documents/\(document.id)/pdf", hash: document.pdfHash,
        query: [URLQueryItem(name: "version", value: String(document.version))])
      reviewKey = UUID().uuidString.lowercased()
    } catch {
      reloadNeeded = (error as? DocumentServiceFailure)?.status == 409
      self.error = reloadNeeded ? "This draft changed. Reload it to see the current PDF."
        : "Your draft is saved. Its PDF couldn’t open. Try again."
      reported?("draft_saved_pdf_unavailable")
    }
  }
}
private struct VoiceDocumentJobs: Decodable { let jobs: [Job] }

extension VoiceDocumentDraft {
  func abandonVATSetup() { vatJob = nil }
  func resumeAfterVATSetup() async {
    guard let job = vatJob, let profile = workspace.profile, profile.canAddVAT else { return }
    if let revision {
      var input = revision.input
      input.profileVersion = profile.version
      self.revision = (revision.original, input)
      vatJob = nil
      _ = await saveRevision()
    } else { await choose(job) }
  }
}
