import SwiftUI

struct JobView: View {
  var store: MargaretStore
  let job: Job
  @State private var notes: [SiteNote] = []
  @State private var notesContext: NoteDraftContext?
  @State private var error: String?
  @State private var loading = true
  @State private var loadGeneration = 0
  @State private var showCustomerLink = false
  @State private var showAddress = false
  @State private var showSchedule = false
  @State private var archiving: JobArchiveModel
  @State private var confirmingArchive = false
  @State var customerExpanded = false
  private struct JobCall: Identifiable {
    let requestedAt = ContinuousClock.now
    let id = UUID()
    let api: VoiceAPI
    let label: String
  }
  private struct NoteEditor: Identifiable { let id = UUID() }
  @State private var activeCall: JobCall?
  @State private var activeEditor: NoteEditor?
  @Environment(\.dismiss) private var dismiss

  init(
    store: MargaretStore, job: Job, customerExpanded: Bool = false,
    archiveModel: JobArchiveModel? = nil
  ) {
    self.store = store
    self.job = job
    _customerExpanded = State(initialValue: customerExpanded)
    _archiving = State(initialValue: archiveModel ?? JobArchiveModel(api: store.session.documentAPI()))
  }
  private var currentJob: Job { (store.jobs + store.archivedJobs).first { $0.id == job.id } ?? job }
  private var office: Bool {
    ["owner", "admin"].contains(
      store.session.businesses.first { $0.id == store.session.businessID }?.role ?? "")
  }
  private var context: NoteDraftContext? {
    guard let customerId = currentJob.customerID, let version = currentJob.contextVersion else {
      return nil
    }
    return NoteDraftContext(customerId: customerId, contextVersion: version)
  }
  private struct LoadKey: Hashable {
    let customerId: String?
    let version: Int?
    let save: UUID?
  }
  private var hasDraft: Bool {
    !(store.memory.notes[job.id] ?? "").isEmpty || !store.memory.attachments(jobID: job.id).isEmpty
  }
  private var visibleNotes: [SiteNote] { notesContext == context ? notes : [] }
  private var headerActions: [MargaretHeaderAction] {
    guard office, !currentJob.isArchived else { return [] }
    return [
      MargaretHeaderAction(
        title: "Archive job", systemImage: "archivebox", disabled: archiving.blocked,
        perform: {
          if archiving.pending != nil { saveArchive() } else { confirmingArchive = true }
        })
    ]
  }

  private func load() async {
    let selected = currentJob
    let expected = context
    loadGeneration += 1
    let generation = loadGeneration
    loading = true
    defer { if generation == loadGeneration && expected == context { loading = false } }
    do {
      let loaded = try await store.notes(job: selected)
      guard generation == loadGeneration && expected == context && !Task.isCancelled else { return }
      notes = loaded
      notesContext = expected
      error = nil
    } catch is CancellationError {} catch {
      guard generation == loadGeneration && expected == context && !Task.isCancelled else { return }
      self.error = "I couldn’t load the saved notes. Try again when you’re connected."
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(
        title: currentJob.isArchived ? "Archived job" : "Job", back: { dismiss() },
        actions: headerActions, actionsLabel: "Job options",
        disabled: archiving.busy, busy: loading || archiving.busy,
        activityLabel: archiving.busy ? "Updating job" : "Getting your notes")
      MargaretPage {
        JobSummaryView(
          job: currentJob, weather: store.weather, expanded: $customerExpanded,
          customer: { showCustomerLink = true }, address: { showAddress = true },
          schedule: { showSchedule = true })
        if !currentJob.isArchived {
          Button("Call Margaret", systemImage: "phone") {
            var api = store.session.voiceAPI()
            api.context = .job(currentJob)
            activeCall = JobCall(api: api, label: "\(currentJob.customer) · \(currentJob.title)")
          }
          .accessibilityIdentifier("call-about-job")
          .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
        }
        if store.session.businesses.first(where: { $0.id == store.session.businessID })?.role
          != "crew" {
          NavigationLink("Documents") { DocumentsView(store: store, job: currentJob) }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
        }
        MargaretSection(title: "Notes") {
          if let error {
            MargaretFeedback(text: error)
            Button("Try again") { Task { await load() } }
              .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
              .disabled(loading)
          }
          if !visibleNotes.isEmpty {
            VStack(alignment: .leading, spacing: 20) {
              ForEach(visibleNotes) { note in
                VStack(alignment: .leading, spacing: 8) {
                  if let date = note.savedDate {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                      .font(.callout).foregroundStyle(MargaretTheme.muted)
                  }
                  if !note.body.isEmpty {
                    Text(note.body).textSelection(.enabled)
                      .frame(maxWidth: .infinity, alignment: .leading)
                  }
                  if let files = note.attachments, !files.isEmpty {
                    NoteFileList(
                      api: store.session.documentAPI(), memory: store.memory, jobID: job.id,
                      noteID: note.id, files: files)
                  }
                }
                Divider()
              }
            }
          } else if !loading && error == nil {
            Text("No notes yet. Add anything you need to remember about this job.")
              .foregroundStyle(MargaretTheme.muted)
          }
        }
        if let warning = store.memory.storageWarning { MargaretFeedback(text: warning) }
        if office, !currentJob.isArchived {
          if let error = archiving.error { MargaretFeedback(text: error) }
        }
      }
      .disabled(archiving.busy)
      MargaretBottomAction {
        if currentJob.isArchived {
          if office {
            JobArchiveControl(model: archiving, job: currentJob, changed: archiveChanged)
          }
        } else {
          VStack(alignment: .leading, spacing: 12) {
            if hasDraft {
              Text("You have an unfinished note.")
                .font(.callout).foregroundStyle(MargaretTheme.muted)
            }
            Button(hasDraft ? "Continue note" : "Add note", systemImage: "square.and.pencil") {
              activeEditor = NoteEditor()
            }
            .accessibilityIdentifier("open-note-editor")
          }
        }
      }
      .disabled(archiving.busy)
    }
    .foregroundStyle(MargaretTheme.ink)
    .background(MargaretTheme.ground)
    .modifier(JobArchiveConfirmation(
      job: currentJob, archiving: true, confirming: $confirmingArchive, save: saveArchive))
    .margaretFullScreenCover(
      item: $activeCall, onDismiss: { Task { await load() } },
      content: { snapshot in
        CallView(api: snapshot.api, contextLabel: snapshot.label, requestedAt: snapshot.requestedAt)
      }
    )
    .toolbar(.hidden, for: .navigationBar)
    .margaretSheet(isPresented: $showSchedule) {
      JobScheduleView(store: store, job: currentJob).presentationDetents([.large])
    }
    .margaretSheet(isPresented: $showAddress) {
      JobAddressView(store: store, job: currentJob).presentationDetents([.large])
    }
    .margaretSheet(
      isPresented: $showCustomerLink, onDismiss: { Task { await load() } },
      content: { CustomerRecordView(store: store, job: currentJob) }
    )
    .margaretSheet(
      item: $activeEditor, onDismiss: { Task { await load() } },
      content: { editor in
        NoteEditorView(store: store, job: currentJob) {
          // A late save must not close an editor opened after the request began.
          if activeEditor?.id == editor.id {
            activeEditor = nil
          }
        }
        .presentationDetents([.large])
      }
    )
    .task(
      id: LoadKey(
        customerId: currentJob.customerID, version: currentJob.contextVersion,
        save: store.completedNoteSaves[job.id])
    ) {
      store.memory.lastJobID = job.id
      await load()
    }
  }

  private func archiveChanged(_ saved: Job) {
    store.applyArchiveChange(saved)
    dismiss()
  }

  private func saveArchive() {
    Task { if let saved = await archiving.save(job: currentJob) { archiveChanged(saved) } }
  }

}
