import SwiftUI

struct VoiceCommercialView: View {
  let coordinator: VoiceCommercialCoordinator
  let call: VoiceCommercialCall
  var attachments: CallAttachmentCoordinator?
  @State private var workspace: DocumentWorkspace?
  @State private var error: String?
  var body: some View {
    Group {
      if let workspace, call.template != nil {
        NavigationStack {
          DocumentTemplateView(
            workspace: workspace, proposed: call.template,
            selected: { _ in
              coordinator.finish(status: "business_template_style_saved_for_future_documents")
            }, cancelled: { coordinator.finish(status: "cancelled") })
        }
      } else if let draft = coordinator.draft {
        VoiceDocumentView(draft: draft, attach: attachments.flatMap { coordinator -> (() -> Void)? in
          guard coordinator.canOpen else { return nil }
          return { coordinator.open(estimate: draft.document) }
        }) {
          coordinator.finish(status: "closed_check_documents_for_saved_drafts")
        }
      } else {
        VStack(spacing: 0) {
          MargaretHeader(title: "Your PDF style", close: { coordinator.finish(status: "cancelled") })
          MargaretPage {
            if let error {
              MargaretFeedback(text: error)
              Button("Try again") { Task { await load() } }
                .buttonStyle(MargaretButtonStyle(primary: false))
            } else { ProgressView("Loading your style…") }
          }
        }.background(MargaretTheme.ground)
      }
    }
    .margaretSheet(isPresented: Binding(get: { attachments?.presented == true }, set: { _ in })) {
      if let attachments { CallAttachmentPicker(coordinator: attachments) }
    }
    .alert("Layout not confirmed", isPresented: Binding(get: { coordinator.layoutError != nil },
      set: { if !$0 { coordinator.clearLayoutError() } })) {
      Button("Retry") {
        if let key = coordinator.layoutReviewKey {
          Task { await coordinator.keepVisibleLayout(key: key, blocked: attachments?.reviewing == true) }
        }
      }
      Button("Keep reviewing", role: .cancel) {}
    } message: { Text("Your draft is saved. Margaret couldn’t confirm the layout for future documents.") }
    .interactiveDismissDisabled()
    .onAppear { coordinator.presenting(call.id) }
    .task { await load() }

  }
  private func load() async {
    guard call.template != nil, let api = coordinator.api else { return }
    let workspace = DocumentWorkspace(api: api, owner: coordinator.owner)
    error = nil
    do {
      try await workspace.settings()
      self.workspace = workspace
    } catch { self.error = error.localizedDescription }
  }
}
