import SwiftUI

struct JobView: View {
  var store: MargaretStore
  let job: Job
  var justCreated = false
  @State private var notes: [SiteNote] = []
  @State private var error: String?
  @State private var saving = false
  @State private var loading = true
  @State private var confirmation: String?
  @State private var clearedDraft: String?
  @State private var saveCount = 0
  @FocusState private var editingNote: Bool

  private var draft: Binding<String> {
    Binding(
      get: { store.memory.notes[job.id] ?? "" },
      set: {
        store.memory.notes[job.id] = $0
        confirmation = nil
        clearedDraft = nil
      })
  }

  private func load() async {
    loading = true
    defer { loading = false }
    do {
      notes = try await store.notes(jobID: job.id)
      error = nil
    } catch is CancellationError {} catch {
      self.error = "I couldn’t load the saved notes. Try again when you’re connected."
    }
  }

  private func save() async {
    saving = true
    error = nil
    defer { saving = false }
    do {
      let note = try await store.saveNote(jobID: job.id, text: draft.wrappedValue)
      notes.append(note)
      store.memory.notes[job.id] = nil
      clearedDraft = nil
      editingNote = false
      confirmation = "Saved to this job"
      saveCount += 1
    } catch is CancellationError {} catch {
      self.error =
        "I couldn’t confirm the save. Your note is still here. Check the saved notes before trying again."
    }
  }

  var body: some View {
    Form {
      Section {
        VStack(alignment: .leading, spacing: 10) {
          Text(job.title).font(.title2.weight(.semibold))
          Text(job.customer).font(.body)
          if !job.site.isEmpty {
            Label(job.site, systemImage: "mappin.and.ellipse").foregroundStyle(.secondary)
          }
          JobStatus(status: job.status)
        }
        .padding(.vertical, 8)
        if justCreated && confirmation == nil && saveCount == 0 {
          Label("Job saved. Add a note whenever you’re ready.", systemImage: "checkmark.circle")
            .foregroundStyle(MargaretTheme.accent)
        }
      }
      Section {
        if loading { ProgressView("Getting your notes…") }
        ForEach(notes) { note in
          Text(note.body).padding(.vertical, 6).textSelection(.enabled)
        }
        ZStack(alignment: .topLeading) {
          if draft.wrappedValue.isEmpty {
            Text("Anything to remember about this job?")
              .foregroundStyle(.secondary)
              .padding(.top, 8).padding(.leading, 5)
              .allowsHitTesting(false)
              .accessibilityHidden(true)
          }
          TextEditor(text: draft)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 140)
            .accessibilityLabel("Site note")
            .focused($editingNote)
            .disabled(saving)
        }
        if let confirmation {
          HStack {
            Label(
              confirmation,
              systemImage: clearedDraft == nil ? "checkmark.circle" : "arrow.uturn.backward")
            Spacer()
            if let clearedDraft {
              Button("Undo") {
                store.memory.notes[job.id] = clearedDraft
                self.clearedDraft = nil
                self.confirmation = nil
              }
            }
          }
          .foregroundStyle(MargaretTheme.accent)
          .accessibilityIdentifier("note-feedback")
        }
        if let error {
          Label(error, systemImage: "exclamationmark.circle")
          Button("Check saved notes") { Task { await load() } }.disabled(saving || loading)
        }
        if let warning = store.memory.storageWarning {
          Label(warning, systemImage: "exclamationmark.circle")
        }
        Button {
          Task { await save() }
        } label: {
          HStack {
            if saving { ProgressView() }
            Text(saving ? "Saving…" : "Save note")
          }
          .frame(maxWidth: .infinity, minHeight: 44)
        }
        .modifier(MargaretPrimaryButton())
        .disabled(
          draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || saving
            || loading)
        if !draft.wrappedValue.isEmpty {
          Button("Clear draft", role: .destructive) {
            clearedDraft = draft.wrappedValue
            store.memory.notes[job.id] = nil
            confirmation = "Draft cleared"
          }.disabled(saving)
        }
      } header: {
        Text("Notes").textCase(nil)
      }
    }
    .formStyle(.grouped)
    .navigationTitle("Job details")
    .navigationBarTitleDisplayMode(.inline)
    .sensoryFeedback(.success, trigger: saveCount)
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("Done") { editingNote = false }
      }
    }
    .task {
      store.memory.lastJobID = job.id
      await load()
    }
  }
}
