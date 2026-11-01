import SwiftUI

@main struct MargaretApp: App {
    @State private var session = AuthSession()
    var body: some Scene {
        WindowGroup {
            Group {
                if session.loading { ProgressView("Opening Margaret…") }
                else if session.user == nil { SignInView(session: session) }
                else if let businessID = session.businessID {
                    WorkspaceView(session: session).id(businessID)
                } else { BusinessView(session: session) }
            }
            .tint(MargaretTheme.accent)
            .task { await session.restore() }
        }
    }
}

struct HomeView: View {
    @Bindable var store: MargaretStore
    @State private var showEnquiry = false

    private var openJobs: Int {
        store.jobs.filter { !["completed", "cancelled"].contains($0.status) }.count
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Your working day")
                            .font(.title2.weight(.bold))
                        if store.loading && store.jobs.isEmpty {
                            ProgressView("Getting your day ready…")
                        } else {
                            Text(openJobs == 0
                                 ? "Your desk is clear. Tell me about the next job."
                                 : "You’ve \(openJobs) open \(openJobs == 1 ? "job" : "jobs"). Let’s keep things moving.")
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 8)
                }
                if let error = store.error ?? store.session.error {
                    Section {
                        Label(error, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                        Button("Try again") { Task { await store.refresh() } }
                    }
                }
                Section {
                    if store.jobs.isEmpty && !store.loading {
                        ContentUnavailableView {
                            Label("Start with the next job", systemImage: "text.bubble")
                        } description: {
                            Text("Add an enquiry and keep the details together.")
                        } actions: {
                            Button("Add an enquiry") { showEnquiry = true }
                                .modifier(MargaretPrimaryButton())
                        }
                    }
                    ForEach(store.jobs) { job in
                        NavigationLink {
                            JobView(store: store, job: job)
                        } label: {
                            JobRow(job: job)
                        }
                    }
                } header: {
                    Text("Jobs").textCase(nil)
                } footer: {
                    PilotNotice(text: store.modeDescription)
                        .padding(.top, 12)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(20)
            .navigationTitle("Margaret.")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Sign out") { Task { await store.session.signOut() } }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New enquiry", systemImage: "plus") { showEnquiry = true }
                }
            }
            .refreshable { await store.refresh() }
            .task { await store.refresh() }
            .sheet(isPresented: $showEnquiry) {
                EnquiryView(store: store)
                    .tint(MargaretTheme.accent)
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(32)
            }
        }
    }
}
