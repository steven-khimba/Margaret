import Foundation
import Observation

struct VoiceDocumentLine: Decodable, Sendable {
  let description: String
  let quantity: String?
  let unitPrice: String?
  enum PricingBasis: String, Decodable { case fixedJob = "fixed_job", unitRate = "unit_rate", unspecified }
  var pricingBasis: PricingBasis?
  var billedQuantity: String? { pricingBasis == .fixedJob && quantity == nil ? "1" : quantity }
  var valid: Bool {
    !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && description.count <= 500
      && (pricingBasis != .fixedJob || quantity == nil || quantity.flatMap({ Decimal(string: $0) }) == 1)
      && (quantity.map {
        $0.range(of: #"^\d{1,5}(\.\d{1,3})?$"#, options: .regularExpression) != nil
      } ?? true)
      && (unitPrice.map {
        $0.range(of: #"^\d{1,7}(\.\d{1,2})?$"#, options: .regularExpression) != nil
      } ?? true)
  }
}
struct VoiceDocumentDetails: Decodable, Sendable {
  let kind: String
  let workDescription: String
  let notes: String
  let lines: [VoiceDocumentLine]
  var requiresVat: Bool?
  var missingField: String? {
    for (offset, line) in lines.enumerated() {
      if line.unitPrice == nil { return "net_unit_price_for_line_\(offset + 1)" }
      if line.billedQuantity == nil { return "quantity_for_line_\(offset + 1)" }
    }
    return nil
  }
  var valid: Bool {
    ["estimate", "quote", "invoice"].contains(kind) && workDescription.count <= 3000
      && notes.count <= 2000
      && !lines.isEmpty && lines.count <= 20 && lines.allSatisfy(\.valid)
  }
}
struct VoiceTemplateChanges: Decodable, Sendable {
  let layout: String?
  let accent: String?
  let logoPosition: String?
  let logoWidth: Int?
  let bankPosition: String?
  let photoLayout: String?
  let footer: String?
  let wantsLogoUpload: Bool
  var valid: Bool {
    (layout.map { ["classic", "letterhead", "compact"].contains($0) } ?? true)
      && (accent.map { ["ink", "forest", "blue"].contains($0) } ?? true)
      && (logoPosition.map { ["left", "center", "right"].contains($0) } ?? true)
      && (logoWidth.map { [64, 96, 144].contains($0) } ?? true)
      && (bankPosition.map { ["after_totals", "footer", "header_right"].contains($0) } ?? true)
      && (photoLayout.map { ["grid", "full_width"].contains($0) } ?? true)
      && (footer.map { $0.count <= 1000 } ?? true)
  }
  func apply(to spec: inout DocumentTemplateSpec) {
    if let layout { spec.layout = layout }
    if let accent { spec.accent = accent }
    if let logoPosition { spec.logoPosition = logoPosition }
    if let logoWidth { spec.logoWidth = logoWidth }
    if let bankPosition { spec.bankPosition = bankPosition }
    if let photoLayout { spec.photoLayout = photoLayout }
    if let footer { spec.footer = footer }
  }
}
struct VoiceCommercialCall: Identifiable, Sendable {
  let id: String
  var document: VoiceDocumentDetails?
  var template: VoiceTemplateChanges?
}
extension VoiceWireEvent {
  var commercialCall: VoiceCommercialCall? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", let id = item.callID,
      !id.isEmpty, id.count <= 256,
      ["prepare_document", "customize_document_template"].contains(item.name)
    else { return nil }
    guard let arguments = item.arguments, arguments.utf8.count <= 12_000 else {
      return VoiceCommercialCall(id: id)
    }
    let data = Data(arguments.utf8)
    if item.name == "prepare_document",
      let details = try? JSONDecoder().decode(VoiceDocumentDetails.self, from: data), details.valid {
      return VoiceCommercialCall(id: id, document: details)
    }
    if item.name == "customize_document_template",
      let changes = try? JSONDecoder().decode(VoiceTemplateChanges.self, from: data), changes.valid {
      return VoiceCommercialCall(id: id, template: changes)
    }
    return VoiceCommercialCall(id: id)
  }
}
@MainActor @Observable final class VoiceCommercialCoordinator {
  private(set) var pending: VoiceCommercialCall?
  private(set) var error: String?
  private(set) var draft: VoiceDocumentDraft?
  let api: DocumentAPI?
  let owner: Bool
  private(set) var context: LearningSelection
  private let transport: any VoiceTransport
  private var seen: Set<String> = []
  private var closed = false
  private var reported = false
  private var revisionCallID: String?
  private var attachmentBundles: [String: VoiceDocumentAttachmentBundle] = [:]
  init(api: VoiceAPI, transport: any VoiceTransport) {
    self.api = api.documents
    owner = api.documentOwner
    context = api.context
    self.transport = transport
  }
  func queueAttachments(_ bundle: VoiceDocumentAttachmentBundle) throws {
    let old = attachmentBundles[bundle.job.id]
    let files = (old?.files ?? []) + bundle.files
    let photos = (old?.photos ?? []) + bundle.photos
    guard files.count <= 5, photos.count <= 6 else { throw NoteFileFailure.limit }
    attachmentBundles[bundle.job.id] = VoiceDocumentAttachmentBundle(job: bundle.job, files: files, photos: photos,
      filenames: (old?.filenames ?? [:]).merging(bundle.filenames) { _, latest in latest })
  }
  func attachmentsForActiveJob() -> VoiceDocumentAttachmentBundle? {
    guard let id = context.jobId, let bundle = attachmentBundles[id], bundle.context == context else { return nil }
    return bundle
  }
  private(set) var presentedID: String?
  func presenting(_ id: String) { if pending?.id == id { presentedID = id } }
  var showReview: Bool {
    guard let pending else { return false }
    if presentedID == pending.id { return true }
    guard let draft else { return true }
    return draft.pdf != nil || draft.error != nil || draft.editor != nil || (draft.loaded && context.jobId == nil)
  }
  func dismissCompletedDraft() {
    guard revisionCallID == nil, reported, draft?.revisionPending != true,
      draft?.document != nil, !draftIsBusy else { return }
    pending = nil
    draft = nil
  }
  private var draftIsBusy: Bool { draft?.busy == true || draft?.saving == true }
  func bindSavedJob(_ job: Job) {
    guard !closed, job.customerID != nil, job.contextVersion != nil else { return }
    if pending != nil {
      guard let saved = draft?.document, !draftIsBusy,
        saved.snapshot.context.jobId == job.id, saved.snapshot.context.customerId == job.customerID,
        saved.snapshot.context.contextVersion == job.contextVersion else { return }
    }
    context = .job(job)
  }
  func receive(_ call: VoiceCommercialCall, busy: Bool) {
    guard !closed, !seen.contains(call.id) else { return }
    seen.insert(call.id)
    guard call.document != nil || call.template != nil else {
      reply(
        call.id, status: "invalid_document_details_nothing_saved_ask_for_shorter_corrected_details")
      return
    }
    guard api != nil else {
      reply(call.id, status: "document_editor_unavailable")
      return
    }
    guard !busy, pending == nil else {
      reply(call.id, status: "busy_reviewing_details")
      return
    }
    guard call.template == nil || owner else {
      reply(call.id, status: "business_owner_required")
      return
    }
    if let missing = call.document?.missingField {
      reply(call.id, status: "draft_not_saved_ask_for_" + missing)
      return
    }
    reported = false
    if let details = call.document, let api {
      let bundle = details.kind == "estimate" ? attachmentsForActiveJob() : nil
      let draft = VoiceDocumentDraft(
        workspace: DocumentWorkspace(api: api, owner: owner), context: context, details: details,
        attachments: bundle)
      draft.didSave = { [weak self] saved in
        if let bundle, saved.snapshot.attachments?.map(\.input) == bundle.files,
          self?.attachmentBundles[bundle.job.id]?.files == bundle.files {
          self?.attachmentBundles[bundle.job.id] = nil
        }
      }
      draft.reported = { [weak self] status in self?.report(status: status) }
      self.draft = draft
    }
    pending = call
  }
  func finish(status: String) {
    report(status: status)
    self.pending = nil
    draft = nil
  }
  private func report(status: String) {
    guard !closed, let pending else { return }
    if let id = revisionCallID {
      revisionCallID = nil
      reply(id, status: status)
      return
    }
    if reported {
      if status == "draft_saved_pdf_displayed", let key = draft?.visibleReviewKey,
        let tax = draft?.document?.snapshot.tax {
        do { try transport.pdfVisible(key, askLayout: needsLayoutChoice, vatMinor: tax) } catch {
          self.error = "The PDF is open. Use Close to return to the call."
        }
      }
      return
    }
    reported = true
    reply(pending.id, status: status)
  }
  func close() {
    closed = true
    if draft?.vatJob != nil { draft?.abandonVATSetup(); pending = nil; draft = nil }
    if draft?.document == nil && draft?.saving != true { pending = nil; draft = nil }
  }
  func revisePDF(_ revision: VoiceDraftRevision, blocked: Bool) async {
    guard !closed, seen.insert(revision.id).inserted else { return }
    guard !blocked, !reviewingPDF, revisionCallID == nil, reported, let draft else {
      reply(revision.id, status: "no_matching_pdf_review")
      return
    }
    revisionCallID = revision.id
    let status = await draft.revise(revision)
    // A successful write still waits for the replacement PDF view to appear.
    if revisionCallID == revision.id, status != "revision_saved_opening_pdf" { report(status: status) }
  }
  var layoutReviewKey: String? { needsLayoutChoice ? draft?.visibleReviewKey : nil }
  private var completedReview: (key: String, status: String)?
  private(set) var layoutError: String?
  func clearLayoutError() { layoutError = nil }
  func keepVisibleLayout(key: String, blocked: Bool) async {
    let outcome = await completeReview(key: key, keepLayout: true, blocked: blocked)
    if !closed && outcome != "no_matching_pdf_review" {
      do { try transport.layoutOutcome(outcome) } catch {
        self.error = "The layout result could not reach the call."
      }
    }
  }
  func finishPDF(_ review: VoicePDFReview, blocked: Bool) async {
    guard !closed, seen.insert(review.id).inserted else { return }
    let status = await completeReview(key: review.key, keepLayout: review.keepLayout, blocked: blocked)
    if !closed { reply(review.id, status: status) }
  }
  private func completeReview(key: String, keepLayout: Bool, blocked: Bool) async -> String {
    if let completedReview, completedReview.key == key { return completedReview.status }
    guard !closed, !blocked, !reviewingPDF, let draft, let doc = draft.document,
      draft.pdf != nil, !draft.busy, key == draft.visibleReviewKey, reported else { return "no_matching_pdf_review" }
    layoutError = nil
    reviewingPDF = true
    defer { reviewingPDF = false }
    var status = "pdf_review_closed_draft_only"
    if keepLayout, owner, let pref = draft.workspace.preference, !pref.confirmed {
      do {
        guard pref.template.id == doc.snapshot.template.id else { throw DocumentFailure.changed }
        let result: DocumentPreference = try await draft.workspace.api.request(
          "api/document-templates/\(pref.template.id)/activate", method: "POST",
          body: TemplateActivation(preferenceVersion: pref.version))
        guard result.confirmed, result.template.id == pref.template.id else { throw DocumentFailure.changed }
        draft.workspace.preference = result
        status = "pdf_review_closed_layout_saved"
      } catch {
        layoutError = "The layout could not be confirmed. Keep this PDF open and retry, or close it."
        return "layout_save_unconfirmed_pdf_still_open"
      }
    }
    completedReview = (key, status)
    if self.draft === draft { dismissCompletedDraft() }
    return status
  }
  private var needsLayoutChoice: Bool { owner && draft?.workspace.preference?.confirmed == false }
  private var reviewingPDF = false
  private func reply(_ id: String, status: String) {
    let displayed = status == "draft_saved_pdf_displayed"
    do {
      try transport.toolResult(callID: id, output: VoiceToolOutput(status: status,
        reviewKey: displayed ? draft?.visibleReviewKey : nil, askLayout: displayed ? needsLayoutChoice : nil,
        vatMinor: displayed ? draft?.document?.snapshot.tax : nil))
    } catch {
      self.error = "The result could not reach the call. Check Documents after the call."
    }
  }
}
