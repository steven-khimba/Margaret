import SwiftUI

struct VoiceDocumentView: View {
  @State private var showVATSettings = false
  let draft: VoiceDocumentDraft
  var attach: (() -> Void)?
  let close: () -> Void
  private var title: String {
    if draft.vatJob != nil { return "Check VAT" }
    if draft.busy || draft.needsSaveRetry { return "Your draft" }
    return draft.document == nil ? "Choose the job" : "Draft saved"
  }
  var body: some View {
    Group {
      if let pdf = draft.pdf {
        DocumentPDFView(
          data: pdf, filename: draft.document?.number ?? "Margaret-draft", closed: close,
          actions: attach.map { action in [.init(title: "Add photos or files", systemImage: "paperclip",
            disabled: draft.document?.status != "draft" || draft.document?.snapshot.kind != "estimate",
            perform: action)] } ?? [])
          .onAppear { draft.appeared(key: draft.reviewKey) }
          .onChange(of: draft.reviewKey) { _, key in draft.appeared(key: key) }
      } else if let editor = draft.editor {
        DocumentEditorView(
          workspace: draft.workspace, job: editor.job, editing: nil,
          saved: { result in Task { await draft.accept(result) } }, cancelled: close,
          input: editor.input)
      } else {
        VStack(spacing: 0) {
          MargaretHeader(
            title: title,
            close: close, disabled: draft.busy, busy: draft.busy)
          MargaretPage {
            if draft.busy {
              Text(draft.saving ? "Saving your draft…" : draft.document == nil
                ? "Loading document details…" : "Opening your draft PDF…")
                .foregroundStyle(MargaretTheme.muted)
            } else if draft.error == nil {
              Text("Choose the customer and job for this draft.").foregroundStyle(
                MargaretTheme.muted)
              ForEach(draft.jobs) { job in
                Button {
                  Task { await draft.choose(job) }
                } label: {
                  DocumentJobChoiceRow(job: job, jobs: draft.jobs)
                }.buttonStyle(.plain)
              }
              if draft.loaded && draft.jobs.isEmpty {
                Text("Add a job first, then ask Margaret to prepare the document.")
              }
            }
            if let error = draft.error { MargaretFeedback(text: error) }
          }
          if draft.vatJob != nil {
            if draft.workspace.owner {
              MargaretBottomAction { Button("Review VAT settings") { showVATSettings = true } }
            }
          } else if draft.error != nil {
            MargaretBottomAction {
              Button(draft.retryTitle) {
                Task { await draft.retry() }
              }.disabled(draft.busy)
            }
          }
        }
      }
    }
    .background(MargaretTheme.ground)
    .margaretSheet(isPresented: $showVATSettings, onDismiss: {
      Task { await draft.resumeAfterVATSetup() }
    }, content: { DocumentSettingsView(workspace: draft.workspace) })
    .interactiveDismissDisabled()

  }
}
