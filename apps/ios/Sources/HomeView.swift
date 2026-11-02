import SwiftUI

struct HomeView: View {
  @Bindable var store: MargaretStore
  @Environment(\.scenePhase) private var scenePhase
  @State private var showEnquiry = false
  @State private var selectedJob: Job?
  @State private var createdJob: Job?
  @State private var showAccount = false
  @State private var showCall = false

  private var addTitle: String {
    store.memory.enquiry.isEmpty ? "Add a job" : "Continue your draft"
  }
  private var otherJobs: [Job] { store.jobs.filter { $0.id != store.recentJob?.id } }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        MargaretHeader(
          title: "Margaret.", wordmark: true, account: { showAccount = true },
          busy: store.loading, activityLabel: "Getting your jobs")
        MargaretPage {
          if store.jobs.isEmpty {
            MargaretSection(title: "Your jobs") {
              Text("Your jobs and notes stay together here.")
                .foregroundStyle(MargaretTheme.muted)
                .opacity(store.loading ? 0 : 1)
                .accessibilityHidden(store.loading)
              Button(addTitle, systemImage: "plus") { showEnquiry = true }
                .buttonStyle(MargaretButtonStyle(primary: false))
                .disabled(store.loading)
                .opacity(store.loading ? 0 : 1)
                .accessibilityHidden(store.loading)
            }
          } else {
            if let recent = store.recentJob {
              MargaretSection(title: "Pick up where you left off") {
                Button {
                  selectedJob = recent
                } label: {
                  JobRow(job: recent, weather: store.weather)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("resume-job")
              }
            }
            if !otherJobs.isEmpty {
              MargaretSection(title: store.recentJob == nil ? "Your jobs" : "Other jobs") {
                LazyVStack(spacing: 0) {
                  ForEach(otherJobs) { job in
                    Button {
                      selectedJob = job
                    } label: {
                      JobRow(job: job, weather: store.weather)
                    }
                    .buttonStyle(.plain)
                  }
                }
              }
            }
          }
          if !store.weather.reports.isEmpty { ForecastAttribution() }
          if let error = store.error ?? store.session.error {
            VStack(alignment: .leading, spacing: 12) {
              MargaretFeedback(text: error)
              Button("Try again") { Task { await store.refresh() } }
                .buttonStyle(MargaretButtonStyle(primary: false))
            }
          }
        }
        .refreshable { await store.refresh() }
      }
      .background(MargaretTheme.ground)
      .toolbar(.hidden, for: .navigationBar)
      .safeAreaInset(edge: .bottom) {
        MargaretBottomAction {
          VStack(spacing: 12) {
            Button("Call Margaret", systemImage: "phone") { showCall = true }
              .accessibilityIdentifier("call-margaret")
              .buttonStyle(MargaretButtonStyle())
            if !store.jobs.isEmpty {
              Button(addTitle, systemImage: "plus") { showEnquiry = true }
                .buttonStyle(MargaretButtonStyle(primary: false))
            }
          }
        }
      }
      .task { await store.refresh() }
      .onChange(of: scenePhase) { _, phase in if phase != .active { store.weather.cancel() } }
      .onDisappear { store.weather.cancel() }
      .navigationDestination(item: $selectedJob) { job in
        JobView(store: store, job: job)
      }
      .sheet(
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
      .sheet(isPresented: $showAccount) {
        NavigationStack { AccountView(store: store) }.presentationDragIndicator(.visible)
      }
      .fullScreenCover(
        isPresented: $showCall, onDismiss: { Task { await store.refresh() } },
        content: { CallView(api: store.session.voiceAPI()) }
      )
    }
  }
}

private struct AccountView: View {
  let store: MargaretStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var showPermissions = false

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Your account", close: { dismiss() })
      MargaretPage {
        if let email = store.session.user?.email {
          MargaretSection(title: "Signed in as") {
            Text(email).textSelection(.enabled)
          }
        }
        if let business = store.session.businesses.first(where: {
          $0.id == store.session.businessID
        }) {
          MargaretSection(title: "Business") { Text(business.name) }
        }
        if store.session.businesses.first(where: { $0.id == store.session.businessID })?.role
          == "owner" {
          NavigationLink("What Margaret remembers") { LearningView(workspace: store) }
            .foregroundStyle(MargaretTheme.ink).frame(minHeight: 44)
        }
        Button("Camera and microphone") { showPermissions = true }
          .buttonStyle(MargaretButtonStyle(primary: false))
        MargaretSection(title: "This pilot") {
          Text(store.modeDescription).foregroundStyle(MargaretTheme.muted)
        }
        Button("Sign out", role: .destructive) { Task { await store.session.signOut() } }
          .buttonStyle(.plain)
          .frame(minHeight: 44)
          .foregroundStyle(MargaretTheme.danger)
      }
    }
    .background(MargaretTheme.ground)
    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    .sheet(isPresented: $showPermissions) { CallingPermissionSheet() }
  }
}
