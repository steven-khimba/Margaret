import SwiftUI

struct ArchivedJobsView: View {
  let store: MargaretStore
  @State private var model: ArchivedJobsModel
  @State private var selected: Job?
  @State private var searchQuery: String
  @FocusState private var searchFocused: Bool
  @Environment(\.dismiss) private var dismiss
  init(store: MargaretStore, model: ArchivedJobsModel? = nil, searchQuery: String = "") {
    self.store = store
    _model = State(initialValue: model ?? ArchivedJobsModel(api: store.session.documentAPI()))
    _searchQuery = State(initialValue: searchQuery)
  }
  private var matchingJobs: [Job] { JobSearch.results(in: store.archivedJobs, query: searchQuery) }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Archived jobs", back: { dismiss() }, busy: model.busy)
      MargaretPage(keyboardActive: searchFocused, dismissKeyboard: { searchFocused = false }, content: {
        MargaretJobSearch(
          query: $searchQuery, focused: $searchFocused,
          title: "Search archived jobs", identifier: "archived-jobs-search")
        if let error = model.error {
          MargaretFeedback(text: error)
          Button("Try again") { Task { await model.load(into: store) } }
            .buttonStyle(MargaretButtonStyle(primary: false))
        }
        if store.archivedJobs.isEmpty, !model.busy, model.error == nil {
          Text("No archived jobs. Jobs you archive will stay here with their notes and documents.")
            .foregroundStyle(MargaretTheme.muted)
        }
        if !store.archivedJobs.isEmpty, matchingJobs.isEmpty { JobSearchEmpty() }
        LazyVStack(spacing: 12) {
          ForEach(matchingJobs) { job in
            Button {
              searchFocused = false
              selected = job
            } label: {
              VStack(alignment: .leading, spacing: 8) {
                Text(job.title).font(.headline)
                Text(job.customer).foregroundStyle(MargaretTheme.muted)
                if !job.site.isEmpty { Text(job.site).foregroundStyle(MargaretTheme.muted) }
              }
              .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
              .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("archived-job-" + job.id)
          }
        }
      }).refreshable { await model.load(into: store) }
    }
    .foregroundStyle(MargaretTheme.ink).background(MargaretTheme.ground)
    .toolbar(.hidden, for: .navigationBar)
    .navigationDestination(item: $selected) { job in JobView(store: store, job: job) }
    .task { await model.load(into: store) }
  }
}

struct JobArchiveControl: View {
  let model: JobArchiveModel
  let job: Job
  var changed: (Job) -> Void
  @State private var confirming = false
  private var archiving: Bool { model.targetArchived(for: job) }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let error = model.error { MargaretFeedback(text: error) }
      Button {
        if model.pending != nil { save() } else { confirming = true }
      } label: {
        MargaretActionLabel(
          title: archiving ? "Archive job" : "Restore job", busy: model.busy,
          activityLabel: archiving ? "Archiving…" : "Restoring…")
      }
      .accessibilityIdentifier(archiving ? "archive-job" : "restore-job")
      .buttonStyle(MargaretButtonStyle(primary: !archiving, outlined: archiving))
      .disabled(model.busy || model.blocked)
    }
    .modifier(
      JobArchiveConfirmation(
        job: job, archiving: archiving, confirming: $confirming, save: save))
  }
  private func save() {
    Task { if let saved = await model.save(job: job) { changed(saved) } }
  }
}

struct JobArchiveConfirmation: ViewModifier {
  let job: Job
  let archiving: Bool
  @Binding var confirming: Bool
  let save: () -> Void

  func body(content: Content) -> some View {
    content.alert(archiving ? "Archive this job?" : "Restore this job?", isPresented: $confirming) {
      Button(archiving ? "Archive job" : "Restore job", action: save)
        .accessibilityIdentifier("confirm-job-archive")
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        archiving
          ? "\(job.title) will move to Archived jobs. Notes and documents are kept. You can restore it later."
          : "\(job.title) will return to your active jobs with its notes and documents.")
    }
  }
}
