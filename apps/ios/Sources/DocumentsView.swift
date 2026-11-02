import SwiftUI

struct DocumentsView: View {
  let store: MargaretStore
  var job: Job?
  @State private var workspace: DocumentWorkspace
  @State private var choosingJob = false
  @State private var editor: DocumentEditorItem?
  @State private var selected: DocumentIdentity?
  @Environment(\.dismiss) private var dismiss
  init(store: MargaretStore, job: Job? = nil, workspace: DocumentWorkspace? = nil) {
    self.store = store
    self.job = job
    _workspace = State(
      initialValue: workspace
        ?? DocumentWorkspace(
          api: store.session.documentAPI(),
          owner: store.session.businesses.first { $0.id == store.session.businessID }?.role
            == "owner"
        ))
  }
  private var scope: LearningSelection { job.map(LearningSelection.job) ?? LearningSelection() }
  private var documents: [DocumentSummary] {
    workspace.selection == scope ? workspace.documents : []
  }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Documents", back: { dismiss() }, busy: workspace.busy)
      MargaretPage {
        if let job { MargaretSection(title: job.customer) { Text(job.title) } }
        if workspace.owner {
          NavigationLink("Business and bank details") { DocumentSettingsView(workspace: workspace) }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
          NavigationLink("Your PDF style") { DocumentTemplateView(workspace: workspace) }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
        }
        if documents.isEmpty && !workspace.busy {
          MargaretSection(title: "Estimates, quotations and invoices") {
            Text(
              "Prepare a draft, check it here, then approve a fixed PDF. "
                + "Add work photos to estimates and quotations."
            )
            .foregroundStyle(MargaretTheme.muted)
          }
        }
        LazyVStack(spacing: 0) {
          ForEach(documents) { document in
            Button {
              selected = DocumentIdentity(id: document.id)
            } label: {
              VStack(alignment: .leading, spacing: 8) {
                Text(document.number ?? DocumentDisplay.title(document.kind)).font(.headline)
                Text(document.customerName + " · " + document.jobTitle).font(.subheadline)
                HStack {
                  Text(document.status.capitalized)
                  Spacer()
                  Text(DocumentDisplay.money(document.total, currency: document.currency))
                }.font(.footnote).foregroundStyle(MargaretTheme.muted)
              }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 16)
            }.buttonStyle(.plain)
            Divider()
          }
        }
        if workspace.selection == scope, workspace.nextCursor != nil {
          Button("Load more") { Task { await workspace.load(job: job, more: true) } }
            .buttonStyle(MargaretButtonStyle(primary: false))
        }
        if let error = workspace.error { MargaretFeedback(text: error) }
      }.refreshable { await workspace.load(job: job) }
      MargaretBottomAction {
        Button("New document", systemImage: "plus") {
          if let job { open(job) } else { choosingJob = true }
        }.disabled(workspace.busy || workspace.profile == nil)
      }
    }
    .foregroundStyle(MargaretTheme.ink).tint(MargaretTheme.ink).background(MargaretTheme.ground)
    .toolbar(.hidden, for: .navigationBar)
    .task(id: scope) { await workspace.load(job: job) }
    .sheet(isPresented: $choosingJob) {
      DocumentJobChooser(jobs: store.jobs) { chosen in
        choosingJob = false
        open(chosen)
      }
    }
    .sheet(item: $editor) { item in
      DocumentEditorView(
        workspace: workspace, job: item.job, editing: nil,
        saved: { result in
          editor = nil
          selected = DocumentIdentity(id: result.id)
        }, input: item.input)
    }
    .navigationDestination(item: $selected) { identity in
      DocumentReviewView(workspace: workspace, documentID: identity.id, jobs: store.jobs)
    }
  }
  private func open(_ job: Job) {
    do {
      guard let profile = workspace.profile else { throw DocumentFailure.changed }
      var input = DocumentWrite(
        context: try DocumentContext(job: job), profileVersion: profile.version)
      input.billToAddress = job.site
      editor = DocumentEditorItem(job: job, input: input)
    } catch { workspace.error = error.localizedDescription }
  }
}
struct DocumentIdentity: Hashable, Identifiable { let id: String }
struct DocumentEditorItem: Identifiable {
  let id = UUID()
  let job: Job
  let input: DocumentWrite
}
struct DocumentJobChooser: View {
  let jobs: [Job]
  let choose: (Job) -> Void
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Choose the job", close: { dismiss() })
      MargaretPage {
        Text("The document and its photos stay with this customer and job.").foregroundStyle(
          MargaretTheme.muted)
        if jobs.isEmpty { Text("Add a job before creating a document.") }
        ForEach(jobs) { job in
          Button {
            choose(job)
          } label: {
            DocumentJobChoiceRow(job: job, jobs: jobs)
          }.buttonStyle(.plain)
        }
      }
    }.background(MargaretTheme.ground)
  }
}

/// Show the site and distinguish otherwise identical labels without treating names as identity.
struct DocumentJobChoiceRow: View {
  let job: Job
  let jobs: [Job]
  private var ambiguous: Bool {
    jobs.contains {
      $0.id != job.id && $0.customer.lowercased() == job.customer.lowercased()
        && $0.title.lowercased() == job.title.lowercased()
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      JobRow(job: job)
      if !job.site.isEmpty { Text(job.site).font(.footnote).foregroundStyle(MargaretTheme.muted) }
      if ambiguous {
        Text("Customer record \(job.customerID?.suffix(8) ?? "unknown") · Job \(job.id.suffix(8))")
          .font(.caption.monospaced()).foregroundStyle(MargaretTheme.muted)
      }
    }.padding(.bottom, 12)
  }
}
