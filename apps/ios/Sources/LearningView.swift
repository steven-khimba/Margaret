import SwiftUI

struct LearningView: View {
  let workspace: MargaretStore
  @State private var customers: [CustomerRecord] = []
  @State private var selected = "business"
  @State private var loadError: String?
  @FocusState private var editingMemory: Bool
  @Environment(\.dismiss) private var dismiss
  private var context: LearningSelection {
    if selected.hasPrefix("customer:") {
      return LearningSelection(customerId: String(selected.dropFirst(9)))
    }
    if selected.hasPrefix("job:") { return LearningSelection(jobId: String(selected.dropFirst(4))) }
    return LearningSelection()
  }
  private var label: String {
    if let id = context.customerId { return customers.first { $0.id == id }?.label ?? "Customer" }
    if let id = context.jobId {
      return workspace.jobs.first { $0.id == id }.map { "\($0.customer) · \($0.title)" } ?? "Job"
    }
    return "Business-wide"
  }
  private func dismissMemoryKeyboard() { editingMemory = false }
  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        MargaretHeader(title: "Memory", close: { dismiss() })
        MargaretPage(keyboardActive: editingMemory, dismissKeyboard: dismissMemoryKeyboard) {
          MargaretField(title: "Working with") {
            MargaretChoice(title: "Working with", value: label) {
              Button("Business-wide") { selected = "business" }
              ForEach(customers) { customer in
                Button(customer.label) { selected = "customer:\(customer.id)" }
              }
              ForEach(workspace.jobs) { job in
                Button("\(job.customer) · \(job.title)") { selected = "job:\(job.id)" }
              }
            }
          }
          if let loadError { MargaretFeedback(text: loadError) }
          ScopedLearningView(
            session: workspace.session, context: context, label: label, focus: $editingMemory
          ).id(
            selected)
        }
      }
      .background(MargaretTheme.ground)
      .toolbar(.hidden, for: .navigationBar)
      .task {
        do { customers = try await workspace.session.request("api/customers") } catch {
          loadError = error.localizedDescription
        }
      }
    }
  }
}
private struct ScopedLearningView: View {
  @State private var model: LearningStore
  let context: LearningSelection
  let label: String
  var focus: FocusState<Bool>.Binding
  @State private var newMemory = ""
  @State private var editing: LearnedMemory?
  @State private var correction = ""
  init(
    session: AuthSession, context: LearningSelection, label: String, focus: FocusState<Bool>.Binding
  ) {
    _model = State(initialValue: LearningStore(session: session))
    self.context = context
    self.label = label
    self.focus = focus
  }
  private func dismissMemoryKeyboard() { focus.wrappedValue = false }
  var body: some View {
    VStack(alignment: .leading, spacing: MargaretTheme.gap) {
      Text(label).font(.headline)
      if let settings = model.settings {
        MargaretSection(title: "Learning") {
          Text(
            "Chats and call transcripts stay until you delete them. "
              + "Deleting a conversation keeps its learned memories by default."
          ).foregroundStyle(MargaretTheme.muted)
          Text("\(settings.used) of \(settings.cap) learning attempts used this month.")
          if !settings.available {
            Text("Automatic learning is not connected on this server.").foregroundStyle(
              MargaretTheme.muted)
          }
          if settings.mode == "review" {
            Text("New suggestions require review while pilot evaluation runs.").foregroundStyle(
              MargaretTheme.muted)
          }
          Button(settings.enabled == 0 ? "Enable learning" : "Pause learning") {
            Task { await model.toggle(context) }
          }.buttonStyle(MargaretButtonStyle(primary: false))
        }
      }
      MargaretSection(title: "Memories") {
        if model.memories.isEmpty {
          Text("Nothing saved here yet.").foregroundStyle(MargaretTheme.muted)
        }
        ForEach(model.memories) { memory in
          VStack(alignment: .leading, spacing: 12) {
            Text("\(memory.statusLabel) · \(memory.evidenceCount) supporting interactions").font(
              .callout
            ).foregroundStyle(MargaretTheme.muted)
            Text(memory.body)
            if memory.status == "review" {
              Button(memory.source == "legacy_review" ? "Confirm as business-wide" : "Confirm") {
                Task { await model.review(memory, action: "confirm", context: context) }
              }
              .buttonStyle(MargaretButtonStyle(primary: false))
            }
            Button("Edit") {
              correction = memory.body
              editing = memory
            }
            .buttonStyle(MargaretButtonStyle(primary: false))
            Button("Why remembered?") { Task { await model.explain(memory) } }
              .buttonStyle(MargaretButtonStyle(primary: false))
            Button(memory.status == "review" ? "Reject" : "Forget", role: .destructive) {
              Task { await model.forget(memory, context: context) }
            }.buttonStyle(.plain).foregroundStyle(MargaretTheme.danger).frame(minHeight: 44)
          }.padding(.bottom, 12)
        }
        ForEach(model.sources) { Text($0.body).foregroundStyle(MargaretTheme.muted) }
      }
      MargaretSection(title: "Remember this") {
        MargaretField(title: "Preference for \(label)") {
          TextField("Preference", text: $newMemory, axis: .vertical).lineLimit(3...6).focused(focus)
        }
        Button("Confirm and remember") {
          Task {
            focus.wrappedValue = false
            await model.remember(newMemory, context: context)
            if model.error == nil { newMemory = "" }
          }
        }.buttonStyle(MargaretButtonStyle()).disabled(
          newMemory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      NavigationLink("Conversations and drafts") {
        LearningChatView(session: model.session, context: context, label: label)
      }.foregroundStyle(MargaretTheme.ink).frame(minHeight: 44)
      if let error = model.error { MargaretFeedback(text: error) }
    }
    .disabled(model.busy)
    .task { await model.load(context) }
    .sheet(item: $editing) { memory in
      VStack(spacing: 0) {
        MargaretHeader(
          title: "Correct memory",
          close: {
            focus.wrappedValue = false
            editing = nil
          }, closeLabel: "Close correction")
        MargaretPage(
          keyboardActive: focus.wrappedValue, dismissKeyboard: dismissMemoryKeyboard
        ) {
          Text(label).font(.headline)
          MargaretField(title: "Memory") {
            TextField("Memory", text: $correction, axis: .vertical).lineLimit(3...8).focused(focus)
          }
          if let error = model.error { MargaretFeedback(text: error) }
        }
        MargaretBottomAction {
          Button("Save correction") {
            Task {
              await model.review(memory, action: "edit", body: correction, context: context)
              if model.error == nil { editing = nil }
            }
          }.disabled(
            model.busy || correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }.background(MargaretTheme.ground)
    }
  }
}
