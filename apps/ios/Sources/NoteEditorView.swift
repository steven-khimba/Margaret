import SwiftUI

struct NoteEditorView: View {
  let store: MargaretStore
  let job: Job
  let onSaved: () -> Void
  @State private var error: String?
  @State private var saving = false
  @State private var addingAttachments = false
  @State private var clearedDraft: SavedNoteDraft?
  @State private var saveCount = 0
  @FocusState private var editingNote: Bool
  @Environment(\.dismiss) private var dismiss

  private var currentJob: Job { store.jobs.first { $0.id == job.id } ?? job }
  private var excludeLearning: Bool { store.memory.noteExclusion(jobID: job.id) }
  private var draftWarning: String? {
    guard
      !(store.memory.notes[job.id] ?? "").isEmpty
        || !store.memory.attachments(jobID: job.id).isEmpty
    else { return nil }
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

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Add a note", close: { dismiss() })
      ScrollViewReader { scroll in
        MargaretPage(
          keyboardActive: editingNote, dismissKeyboard: { editingNote = false },
          content: {
            VStack(alignment: .leading, spacing: 8) {
              Text(currentJob.title).font(.headline)
              Text("For \(currentJob.customer)").foregroundStyle(MargaretTheme.muted)
            }
            MargaretSection(title: "Note") {
              ZStack(alignment: .topLeading) {
                if draft.wrappedValue.isEmpty {
                  Text("Anything to remember about this job?")
                    .foregroundStyle(MargaretTheme.muted)
                    .padding(.top, 8).padding(.leading, 5)
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
                TextEditor(text: draft)
                  .scrollContentBackground(.hidden)
                  .frame(minHeight: 160)
                  .accessibilityLabel("Site note")
                  .focused($editingNote)
                  .disabled(saving)
              }
              .padding(12)
              .background(
                MargaretTheme.surface,
                in: RoundedRectangle(cornerRadius: MargaretTheme.fieldRadius))
            }
            if let draftWarning { MargaretFeedback(text: draftWarning) }
            if store.memory.pendingNote(jobID: job.id) != nil
              && !store.savingNoteIDs.contains(job.id) {
              MargaretFeedback(
                text:
                  "An earlier save needs confirmation. Save again to check it before saving new writing."
              )
            }
            draftActions
            NoteAttachmentPicker(memory: store.memory, job: currentJob, disabled: saving, busy: $addingAttachments)
            if let error {
              VStack(alignment: .leading, spacing: 16) {
                MargaretFeedback(text: error)
                Button("Check saved notes") { dismiss() }
                  .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
                  .disabled(saving)
              }
              .id("note-save-error")
            }
            if let warning = store.memory.storageWarning { MargaretFeedback(text: warning) }
          }
        )
        .onChange(of: error) { _, message in
          if message != nil {
            editingNote = false
            scroll.scrollTo("note-save-error", anchor: .bottom)
          }
        }
      }
      MargaretBottomAction {
        Button {
          Task { await save() }
        } label: {
          MargaretActionLabel(title: "Save note", busy: store.savingNoteIDs.contains(job.id))
        }
        .accessibilityIdentifier("save-note")
        .disabled(
          (draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && store.memory.attachments(jobID: job.id).isEmpty
            && store.memory.pendingNote(jobID: job.id) == nil)
            || addingAttachments || store.savingNoteIDs.contains(job.id) || draftWarning != nil)
      }
    }
    .foregroundStyle(MargaretTheme.ink)
    .background(MargaretTheme.ground)
    .sensoryFeedback(.success, trigger: saveCount)
    .onChange(of: store.memory.attachments(jobID: job.id)) { _, files in
      if !files.isEmpty { clearedDraft = nil }
    }
    .task {
      do { try store.restorePendingNote(jobID: job.id) } catch {
        self.error = error.localizedDescription
      }
    }
  }

  @ViewBuilder private var draftActions: some View {
    if let clearedDraft {
      Button("Undo") {
        store.memory.restoreNote(jobID: job.id, draft: clearedDraft)
        self.clearedDraft = nil
      }
      .buttonStyle(.plain).frame(minHeight: 44).disabled(saving || addingAttachments)
    } else if !draft.wrappedValue.isEmpty || !store.memory.attachments(jobID: job.id).isEmpty {
      Button("Clear draft", role: .destructive) {
        clearedDraft = SavedNoteDraft(
          text: draft.wrappedValue, context: store.memory.noteContext(jobID: job.id),
          excludeLearning: excludeLearning, attachments: store.memory.attachments(jobID: job.id))
        store.memory.notes[job.id] = nil
      }
      .buttonStyle(.plain).frame(minHeight: 44)
      .foregroundStyle(MargaretTheme.danger).disabled(saving || addingAttachments)
    }
  }

  private func save() async {
    saving = true
    error = nil
    defer { saving = false }
    do {
      _ = try await store.saveNote(
        jobID: job.id, text: draft.wrappedValue)
      clearedDraft = nil
      editingNote = false
      saveCount += 1
      // Another editor may have added writing while this request was in flight.
      if store.memory.notes[job.id] == nil { onSaved() }
    } catch is CancellationError {} catch let fileError as NoteFileFailure {
      self.error = fileError.localizedDescription
    } catch let draftError as NoteDraftError {
      self.error = draftError.localizedDescription
    } catch {
      self.error =
        "I couldn’t confirm the save. Your note is still here. Check the saved notes before trying again."
    }
  }
}
