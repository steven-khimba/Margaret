import SwiftUI

struct HomeView: View {
  @Bindable var store: MargaretStore
  @State private var showEnquiry = false
  @State private var selectedJob: Job?
  @State private var createdJob: Job?
  @State private var showAccount = false

  var body: some View {
    NavigationStack {
      List {
        Section {
          VStack(alignment: .leading, spacing: 12) {
            Text(store.recentJob == nil ? "Ready when you are." : "Pick up where you left off.")
              .font(.title2.weight(.semibold))
              .fixedSize(horizontal: false, vertical: true)
            if store.loading && store.jobs.isEmpty {
              ProgressView("Getting your jobs…")
            } else if let recent = store.recentJob {
              Text(recent.title).font(.headline)
              Text(recent.customer).foregroundStyle(.secondary)
              Button("Open job", systemImage: "arrow.right") { selectedJob = recent }
                .frame(minHeight: 44)
                .accessibilityIdentifier("resume-job")
            } else {
              Text(
                store.jobs.isEmpty
                  ? "Start with a job. We’ll keep the details together."
                  : "Your jobs and notes, all in one place."
              )
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
            }
          }
          .padding(.vertical, 12)
        }
        if let error = store.error ?? store.session.error {
          Section {
            Label(error, systemImage: "exclamationmark.circle")
            Button("Try again") { Task { await store.refresh() } }
          }
        }
        if !store.jobs.isEmpty {
          Section {
            ForEach(store.jobs) { job in
              Button {
                selectedJob = job
              } label: {
                HStack {
                  JobRow(job: job)
                  Spacer(minLength: 8)
                  Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
              }.buttonStyle(.plain)
            }
          } header: {
            Text("Your jobs").textCase(nil)
          }
        }
      }
      .listStyle(.insetGrouped)
      .listSectionSpacing(20)
      .navigationTitle("Margaret.")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Account", systemImage: "person.crop.circle") { showAccount = true }
        }
      }
      .safeAreaInset(edge: .bottom) {
        Button(
          store.memory.enquiry.isEmpty ? "Add a job" : "Continue your draft", systemImage: "plus"
        ) {
          showEnquiry = true
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .modifier(MargaretPrimaryButton())
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Color(uiColor: .systemGroupedBackground))
      }
      .refreshable { await store.refresh() }
      .task { await store.refresh() }
      .navigationDestination(item: $selectedJob) { job in
        JobView(store: store, job: job, justCreated: createdJob?.id == job.id)
      }
      .sheet(
        isPresented: $showEnquiry,
        onDismiss: {
          if let createdJob { selectedJob = createdJob }
        }
      ) {
        EnquiryView(store: store) { createdJob = $0 }
          .tint(MargaretTheme.accent)
          .presentationDragIndicator(.visible)
          .presentationCornerRadius(32)
      }
      .onChange(of: showEnquiry) { _, shown in
        if shown { createdJob = nil }
      }
      .sheet(isPresented: $showAccount) {
        AccountView(store: store)
          .tint(MargaretTheme.accent)
          .presentationDragIndicator(.visible)
      }
    }
  }
}

private struct AccountView: View {
  let store: MargaretStore
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      Form {
        Section {
          if let email = store.session.user?.email { Text(email).textSelection(.enabled) }
          if let business = store.session.businesses.first(where: {
            $0.id == store.session.businessID
          }) {
            Text(business.name)
          }
        }
        Section { Text(store.modeDescription).foregroundStyle(.secondary) }
        Section {
          Button("Sign out", role: .destructive) { Task { await store.session.signOut() } }
        }
      }
      .navigationTitle("Your account")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
  }
}
