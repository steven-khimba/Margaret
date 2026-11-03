import Foundation
import Observation

struct VoiceDocumentLine: Decodable, Sendable {
  let description: String
  let quantity: String?
  let unitPrice: String?
  var valid: Bool {
    !description.isEmpty && description.count <= 500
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
  init(api: VoiceAPI, transport: any VoiceTransport) {
    self.api = api.documents
    owner = api.documentOwner
    context = api.context
    self.transport = transport
  }
  func dismissCompletedDraft() {
    guard reported, draft?.document != nil, draft?.saving != true, draft?.busy != true else { return }
    pending = nil
    draft = nil
  }
  func bindSavedJob(_ job: Job) {
    guard !closed, pending == nil, job.customerID != nil, job.contextVersion != nil else { return }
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
    reported = false
    if let details = call.document, let api {
      let draft = VoiceDocumentDraft(
        workspace: DocumentWorkspace(api: api, owner: owner), context: context, details: details)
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
    guard !closed, !reported, let pending else { return }
    reported = true
    reply(pending.id, status: status)
  }
  func close() {
    closed = true
    if draft?.document == nil && draft?.saving != true { pending = nil; draft = nil }
  }
  private func reply(_ id: String, status: String) {
    do { try transport.toolResult(callID: id, output: VoiceToolOutput(status: status)) } catch {
      self.error = "The result could not reach the call. Check Documents after the call."
    }
  }
}
