import SwiftUI

struct VoiceNoteReview: View {
  @Bindable var coordinator: VoiceNoteCoordinator
  @FocusState private var editing: Bool
  @Environment(\.dynamicTypeSize) private var typeSize
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(
        title: coordinator.title, close: { coordinator.cancel() }, disabled: coordinator.saving)
      ScrollViewReader { scroll in
        MargaretPage(
          keyboardActive: editing, dismissKeyboard: { editing = false },
          content: {
            if coordinator.loading { ProgressView("Loading notes…") }
            if let job = coordinator.selectedJob {
              MargaretField(title: "Job") {
                VStack(alignment: .leading, spacing: 8) {
                  Text(job.title).font(.headline)
                  Text(job.customer).foregroundStyle(MargaretTheme.muted)
                  if !job.site.isEmpty { Text(job.site).foregroundStyle(MargaretTheme.muted) }
                }
              }
              if coordinator.action != "add" { existingNote }
              if coordinator.action == "archive" {
                Text(
                  "This note stays stored and leaves the active notebook and future call context."
                )
                .foregroundStyle(MargaretTheme.muted)
              } else {
                MargaretField(title: coordinator.action == "update" ? "Updated note" : "Note") {
                  TextEditor(text: $coordinator.text).frame(minHeight: 160)
                    .scrollContentBackground(.hidden).focused($editing)
                    .accessibilityLabel("Note text")
                    .disabled(coordinator.attempted || coordinator.saving)
                }
                learningOption
                  .tint(MargaretTheme.ink).disabled(coordinator.attempted)
              }
            } else if !coordinator.loading {
              Text("Choose the job for this note.").foregroundStyle(MargaretTheme.muted)
              ForEach(coordinator.jobs) { job in
                Button {
                  Task { await coordinator.choose(job) }
                } label: {
                  DocumentJobChoiceRow(job: job, jobs: coordinator.jobs)
                }.buttonStyle(.plain)
              }
              if coordinator.jobs.isEmpty {
                Text("Add a job first, then ask Margaret to add a note.")
              }
            }
            if let error = coordinator.error, !coordinator.attempted || typeSize.isAccessibilitySize {
              MargaretFeedback(text: error).id("voice-note-error")
              if coordinator.selectedJob == nil {
                Button("Try again") { Task { await coordinator.load() } }
                  .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
              }
            }
          }
        )
        .onChange(of: coordinator.error) { _, message in
          if message != nil && coordinator.attempted {
            editing = false
            scroll.scrollTo("voice-note-error", anchor: .bottom)
          }
        }
      }
      MargaretBottomAction {
        VStack(alignment: .leading, spacing: 12) {
          if let error = coordinator.error, coordinator.attempted, !typeSize.isAccessibilitySize {
            MargaretFeedback(text: error)
          }
          Button {
            editing = false
            Task { await coordinator.save() }
          } label: {
            MargaretActionLabel(
              title: coordinator.action == "archive" ? "Archive note" : "Save note",
              busy: coordinator.saving)
          }
          .disabled(!coordinator.canSave)
          .accessibilityIdentifier("voice-save-note")
        }
      }
    }
    .foregroundStyle(MargaretTheme.ink).background(MargaretTheme.ground)
    .interactiveDismissDisabled()
    .task { await coordinator.load() }
  }
  @ViewBuilder private var learningOption: some View {
    if typeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 12) {
        Text("Use for future suggestions")
        learningToggle.labelsHidden()
      }
    } else {
      learningToggle
    }
  }
  private var learningToggle: some View {
    Toggle(
      "Use for future suggestions",
      isOn: Binding(
        get: { !coordinator.excludeLearning }, set: { coordinator.excludeLearning = !$0 }))
  }
  @ViewBuilder private var existingNote: some View {
    MargaretSection(title: coordinator.selectedNote == nil ? "Choose the note" : "Original note") {
      if let note = coordinator.selectedNote {
        Text(note.body)
        Button("Choose another note") { coordinator.clearNoteSelection() }
          .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
          .disabled(coordinator.attempted)
      } else {
        ForEach(coordinator.notes) { note in
          Button {
            coordinator.selectNote(note)
          } label: {
            Text(note.body).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          }.buttonStyle(.plain)
        }
        if coordinator.notes.isEmpty {
          Text("There are no active notes for this job.").foregroundStyle(MargaretTheme.muted)
        }
      }
    }
  }
}
