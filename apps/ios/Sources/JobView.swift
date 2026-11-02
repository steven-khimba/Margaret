import SwiftUI

struct JobView: View {
  var store: MargaretStore
  let job: Job
  @State private var notes: [SiteNote] = []
  @State private var notesContext: NoteDraftContext?
  @State private var error: String?
  @State private var saving = false
  @State private var loading = true
  @State private var clearedDraft: SavedNoteDraft?
  @State private var saveCount = 0
  @State private var excludeLearning = false
  @State private var showCustomerLink = false
  private struct JobCall: Identifiable {
    let id = UUID()
    let api: VoiceAPI
    let label: String
  }
  @State private var activeCall: JobCall?
  @FocusState private var editingNote: Bool
  @Environment(\.dismiss) private var dismiss

  private var currentJob: Job { store.jobs.first { $0.id == job.id } ?? job }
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
  private var draftWarning: String? {
    guard !(store.memory.notes[job.id] ?? "").isEmpty else { return nil }
    guard let context = store.memory.noteContext(jobID: job.id) else {
      return NoteDraftError.unbound.localizedDescription
    }
    if context.customerId != currentJob.customerID
      || context.contextVersion != currentJob.contextVersion {
      return NoteDraftError.customerChanged.localizedDescription
    }
    return nil
  }
  private var draft: Binding<String> {
    Binding(
      get: { store.memory.notes[job.id] ?? "" },
      set: {
        store.memory.updateNote(job: currentJob, text: $0)
        clearedDraft = nil
      })
  }

  private func load() async {
    let selected = currentJob
    let expected = context
    loading = true
    defer { if expected == context { loading = false } }
    do {
      let loaded = try await store.notes(job: selected)
      guard expected == context else { return }
      notes = loaded
      notesContext = expected
      error = nil
    } catch is CancellationError {} catch {
      guard expected == context else { return }
      self.error = "I couldn’t load the saved notes. Try again when you’re connected."
    }
  }

  private func save() async {
    saving = true
    error = nil
    defer { saving = false }
    do {
      let submittedContext = store.memory.noteContext(jobID: job.id)
      let note = try await store.saveNote(
        jobID: job.id, text: draft.wrappedValue, excludeLearning: excludeLearning)
      if submittedContext == context {
        notes.append(note)
        notesContext = submittedContext
      }
      clearedDraft = nil
      editingNote = false
      saveCount += 1
    } catch is CancellationError {} catch let draftError as NoteDraftError {
      self.error = draftError.localizedDescription
    } catch {
      self.error =
        "I couldn’t confirm the save. Your note is still here. Check the saved notes before trying again."
    }
  }

  private func dismissKeyboard() { editingNote = false }

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(
        title: "Job details", back: { dismiss() }, busy: loading,
        activityLabel: "Getting your notes")
      MargaretPage(keyboardActive: editingNote, dismissKeyboard: dismissKeyboard) {
        VStack(alignment: .leading, spacing: 10) {
          Text(currentJob.title).font(.title2.weight(.semibold))
          Text(currentJob.customer).font(.body).foregroundStyle(MargaretTheme.muted)
          if !currentJob.site.isEmpty {
            Text(currentJob.site).foregroundStyle(MargaretTheme.muted)
          }
          JobStatus(status: currentJob.status)
        }
        Button("Customer record") { showCustomerLink = true }
          .buttonStyle(MargaretButtonStyle(primary: false))
        Button("Call about this job", systemImage: "phone") {
          var api = store.session.voiceAPI()
          api.context = .job(currentJob)
          activeCall = JobCall(api: api, label: "\(currentJob.customer) · \(currentJob.title)")
        }.buttonStyle(MargaretButtonStyle(primary: false))
        noteComposer
        if !notes.isEmpty && notesContext == context {
          MargaretSection(title: "Saved notes") {
            VStack(alignment: .leading, spacing: 20) {
              ForEach(notes) { note in
                Text(note.body).textSelection(.enabled)
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
            }
          }
        }
      }
    }
    .background(MargaretTheme.ground)
    .fullScreenCover(item: $activeCall) { snapshot in
      CallView(api: snapshot.api, contextLabel: snapshot.label)
    }
    .toolbar(.hidden, for: .navigationBar)
    .sheet(
      isPresented: $showCustomerLink, onDismiss: { Task { await load() } },
      content: { CustomerLinkView(store: store, job: currentJob) }
    )
    .sensoryFeedback(.success, trigger: saveCount)
    .task(
      id: LoadKey(
        customerId: currentJob.customerID, version: currentJob.contextVersion,
        save: store.completedNoteSaves[job.id])
    ) {
      store.memory.lastJobID = job.id
      await load()
    }
  }

  private var noteComposer: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Add a note").font(.headline).accessibilityAddTraits(.isHeader)
      ZStack(alignment: .topLeading) {
        if draft.wrappedValue.isEmpty {
          Text("Anything to remember about this job?")
            .foregroundStyle(MargaretTheme.muted)
            .padding(.top, 8).padding(.leading, 5)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
        TextEditor(text: draft)
          .scrollContentBackground(.hidden)
          .frame(minHeight: 120)
          .accessibilityLabel("Site note")
          .focused($editingNote)
          .disabled(saving)
      }
      .padding(12)
      .background(
        MargaretTheme.surface,
        in: RoundedRectangle(cornerRadius: MargaretTheme.fieldRadius))
      Toggle("Don’t learn from this note", isOn: $excludeLearning).tint(MargaretTheme.ink)
      if let draftWarning { MargaretFeedback(text: draftWarning) }
      Button {
        Task { await save() }
      } label: {
        MargaretActionLabel(title: "Save note", busy: store.savingNoteIDs.contains(job.id))
      }
      .accessibilityIdentifier("save-note")
      .buttonStyle(MargaretButtonStyle())
      .disabled(
        draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          || store.savingNoteIDs.contains(job.id) || loading || draftWarning != nil)
      HStack {
        if let clearedDraft {
          Button("Undo") {
            store.memory.restoreNote(jobID: job.id, draft: clearedDraft)
            self.clearedDraft = nil
          }
          .buttonStyle(.plain).frame(minHeight: 44)
        } else if !draft.wrappedValue.isEmpty {
          Button("Clear draft", role: .destructive) {
            clearedDraft = SavedNoteDraft(
              text: draft.wrappedValue, context: store.memory.noteContext(jobID: job.id))
            store.memory.notes[job.id] = nil
          }
          .buttonStyle(.plain).frame(minHeight: 44).foregroundStyle(MargaretTheme.danger)
        }
      }
      .frame(minHeight: 44)
      .disabled(saving)
      if let error {
        MargaretFeedback(text: error)
        Button("Check saved notes") { Task { await load() } }
          .buttonStyle(MargaretButtonStyle(primary: false))
          .disabled(saving || loading)
      }
      if let warning = store.memory.storageWarning { MargaretFeedback(text: warning) }
    }
  }
}
