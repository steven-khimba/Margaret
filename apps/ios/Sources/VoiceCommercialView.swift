import SwiftUI

struct VoiceCommercialView: View {
  let coordinator: VoiceCommercialCoordinator
  let call: VoiceCommercialCall
  @State private var workspace: DocumentWorkspace?
  @State private var jobs: [Job] = []
  @State private var editor: DocumentEditorItem?
  @State private var error: String?
  @State private var loaded = false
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
      } else if let workspace, let editor {
        DocumentEditorView(
          workspace: workspace, job: editor.job, editing: nil,
          saved: { _ in
            coordinator.finish(status: "draft_saved_pending_separate_owner_approval_in_documents")
          }, cancelled: { coordinator.finish(status: "closed_check_documents_for_saved_drafts") },
          input: editor.input)
      } else {
        VStack(spacing: 0) {
          MargaretHeader(
            title: "Choose the job", close: { coordinator.finish(status: "cancelled") })
          MargaretPage {
            Text("Choose the customer and job for this draft.").foregroundStyle(MargaretTheme.muted)
            if !loaded { ProgressView("Loading jobs…") }
            ForEach(jobs) { job in
              Button {
                choose(job)
              } label: {
                DocumentJobChoiceRow(job: job, jobs: jobs)
              }.buttonStyle(.plain)
            }
            if loaded && jobs.isEmpty {
              Text("Add a job first, then ask Margaret to prepare the document.")
            }
            if let error { MargaretFeedback(text: error) }
          }
        }.background(MargaretTheme.ground)
      }
    }
    .interactiveDismissDisabled()
    .task { await load() }
    .onDisappear {
      if coordinator.pending?.id == call.id {
        coordinator.finish(status: "closed_check_documents_for_saved_drafts")
      }
    }
  }
  private func load() async {
    guard let api = coordinator.api else { return }
    let workspace = DocumentWorkspace(api: api, owner: coordinator.owner)
    self.workspace = workspace
    do {
      try await workspace.settings()
      if call.document != nil {
        let bootstrap: CommercialJobEnvelope = try await api.request("api/bootstrap")
        let all = bootstrap.jobs
        if let jobID = coordinator.context.jobId {
          jobs = all.filter {
            $0.id == jobID && $0.customerID == coordinator.context.customerId
              && $0.contextVersion == coordinator.context.contextVersion
          }
          guard let job = jobs.first else { throw DocumentFailure.changed }
          choose(job)
        } else {
          jobs = all
        }
      }
    } catch { self.error = error.localizedDescription }
    loaded = true
  }
  private func choose(_ job: Job) {
    do {
      guard let details = call.document, let profile = workspace?.profile else {
        throw DocumentFailure.changed
      }
      var input = DocumentWrite(
        context: try DocumentContext(job: job), profileVersion: profile.version)
      input.kind = details.kind
      input.billToAddress = job.site
      input.workDescription = details.workDescription
      input.notes = details.notes
      input.lines = details.lines.map {
        DocumentLineInput(
          description: $0.description, quantity: $0.quantity ?? "", unitPrice: $0.unitPrice ?? "")
      }
      editor = DocumentEditorItem(job: job, input: input)
    } catch { self.error = error.localizedDescription }
  }
}

private struct CommercialJobEnvelope: Decodable { let jobs: [Job] }
