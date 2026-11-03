import SwiftUI

struct HomeView: View {
  @Bindable var store: MargaretStore
  @Environment(\.scenePhase) private var scenePhase
  @State private var showEnquiry = false
  @State private var selectedJob: Job?
  @State private var createdJob: Job?
  @State private var showAccount = false
  @State private var showCall = false
  @State private var callRequestedAt = ContinuousClock.now
  @State private var showArchivedJobs = false
  @State private var showDocuments = false
  @State private var searchQuery: String
  @FocusState private var searchFocused: Bool

  init(store: MargaretStore, searchQuery: String = "") {
    self.store = store
    _searchQuery = State(initialValue: searchQuery)
  }

  private var office: Bool {
    store.session.businesses.first { $0.id == store.session.businessID }?.role != "crew"
  }
  private var jobActions: [MargaretHeaderAction] {
    guard office else { return [] }
    return [
      MargaretHeaderAction(
        title: "New job", systemImage: "plus", disabled: store.jobs.isEmpty && store.loading,
        perform: openEnquiry),
      MargaretHeaderAction(title: "Documents", systemImage: "doc.text") {
        searchFocused = false
        showDocuments = true
      },
      MargaretHeaderAction(title: "Archived jobs", systemImage: "archivebox") {
        showArchivedJobs = true
      }
    ]
  }

  private var orderedJobs: [Job] {
    guard let recent = store.recentJob else { return store.jobs }
    return [recent] + store.jobs.filter { $0.id != recent.id }
  }
  private var matchingJobs: [Job] { JobSearch.results(in: orderedJobs, query: searchQuery) }

  private func openEnquiry() {
    searchFocused = false
    showEnquiry = true
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        MargaretHeader(
          title: "Margaret.", wordmark: true, account: { showAccount = true },
          busy: store.loading, activityLabel: "Getting your jobs")
        MargaretPage(keyboardActive: searchFocused, dismissKeyboard: { searchFocused = false }, content: {
          MargaretSection(
            title: "Jobs",
            menuActions: jobActions, menuLabel: "Jobs options", menuIdentifier: "jobs-options"
          ) {
            MargaretJobSearch(query: $searchQuery, focused: $searchFocused)
            if store.jobs.isEmpty {
              Text("Your jobs and notes stay together here.")
                .foregroundStyle(MargaretTheme.muted)
                .opacity(store.loading ? 0 : 1)
                .accessibilityHidden(store.loading)
            } else if matchingJobs.isEmpty {
              JobSearchEmpty()
            } else {
              LazyVStack(spacing: 12) {
                ForEach(matchingJobs) { job in
                  Button {
                    searchFocused = false
                    selectedJob = job
                  } label: {
                    JobRow(job: job, weather: store.weather)
                  }
                  .buttonStyle(.plain)
                  .accessibilityIdentifier(
                    job.id == store.recentJob?.id ? "resume-job" : "job-" + job.id)
                }
              }
            }
          }
          if let error = store.error ?? store.session.error {
            VStack(alignment: .leading, spacing: 12) {
              MargaretFeedback(text: error)
              Button("Try again") { Task { await store.refresh() } }
                .buttonStyle(MargaretButtonStyle(primary: false))
            }
          }
        })
        .refreshable { await store.refresh() }
      }
      .background(MargaretTheme.ground)
      .toolbar(.hidden, for: .navigationBar)
      .safeAreaInset(edge: .bottom) {
        if !searchFocused {
          MargaretBottomAction {
            Button("Call Margaret", systemImage: "phone") {
              callRequestedAt = .now
              showCall = true
            }
              .accessibilityIdentifier("call-margaret")
              .buttonStyle(MargaretButtonStyle())
          }
        }
      }
      .task { await store.refresh() }
      .onChange(of: scenePhase) { _, phase in if phase != .active { store.weather.suspend() } }
      .onDisappear { store.weather.suspend() }
      .navigationDestination(item: $selectedJob) { job in
        JobView(store: store, job: job)
      }
      .navigationDestination(isPresented: $showDocuments) {
        DocumentsView(store: store)
      }
      .navigationDestination(isPresented: $showArchivedJobs) {
        ArchivedJobsView(store: store)
      }
      .margaretSheet(
        isPresented: $showEnquiry,
        onDismiss: {
          if let createdJob { selectedJob = createdJob }
        },
        content: {
          EnquiryView(store: store) { createdJob = $0 }
            .presentationDragIndicator(.visible)
        }
      )
      .onChange(of: showEnquiry) { _, shown in
        if shown { createdJob = nil }
      }
      .margaretSheet(isPresented: $showAccount) {
        NavigationStack { SettingsView(store: store) }.presentationDragIndicator(.visible)
      }
      .margaretFullScreenCover(
        isPresented: $showCall, onDismiss: { Task { await store.refresh() } },
        content: { CallView(api: store.session.voiceAPI(), requestedAt: callRequestedAt) }
      )
    }
  }
}
