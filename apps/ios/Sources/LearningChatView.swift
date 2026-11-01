import SwiftUI

private struct LearningMessage: Encodable {
  let message: String
  let context: LearningSelection
  let conversationId: String?
  let excludeLearning: Bool
}
private struct DraftRequest: Encodable {
  let context: LearningSelection
  let kind: String
  let instruction: String
}
private struct ConversationDeletion: Encodable {
  let version: Int
  let removeMemories: Bool
}
private struct SuggestedNote: Encodable {
  let customerId: String?
  let contextVersion: Int
  let text: String
  let excludeLearning = true
}

struct LearningChatView: View {
  let session: AuthSession
  let context: LearningSelection
  let label: String
  @Environment(\.dismiss) private var dismiss
  @State private var history: [ConversationSummary] = []
  @State private var selected = ""
  @State private var chat: ConversationDetail?
  @State private var message = ""
  @State private var excluded = false
  @State private var removeMemories = false
  @State private var draft = ""
  @State private var draftContext: DraftContext?
  @State private var kind = "customer_reply"
  @State private var busy = false
  @State private var error: String?
  @State private var requestKey = UUID().uuidString
  @State private var requestBody: LearningMessage?
  @State private var draftKey = UUID().uuidString
  @State private var lastDraft: String?
  @State private var offset = 0
  @FocusState private var editing: Bool

  private func dismissKeyboard() { editing = false }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Talk", close: { dismiss() })
      MargaretPage(keyboardActive: editing, dismissKeyboard: dismissKeyboard) {
        Text(label).font(.headline)
        MargaretField(title: "Conversation") {
          MargaretChoice(
            title: "Conversation",
            value: history.first { $0.id == selected }.map { "\($0.channel) · \($0.id.prefix(8))" }
              ?? "New conversation"
          ) {
            Button("New conversation") { selected = "" }
            ForEach(history) { item in
              Button(
                "\(item.channel) · \(item.id.prefix(8))\(item.historical == 1 ? " · historical" : "")"
              ) { selected = item.id }
            }
          }
        }
        HStack {
          Button("Newer") {
            offset = max(0, offset - 50)
            Task { await reload() }
          }.disabled(offset == 0)
          Spacer()
          Button("Older") {
            offset += 50
            Task { await reload() }
          }.disabled(history.count < 50)
        }.foregroundStyle(MargaretTheme.ink).frame(minHeight: 44)
        if let chat {
          ForEach(chat.items) { item in
            MargaretSection(title: item.speaker == "owner" ? "You" : "Margaret") {
              Text(item.body).textSelection(.enabled)
            }
          }
        }
        if chat?.historical == 1 {
          Text("Historical conversation · read-only. Choose New conversation to continue.")
            .foregroundStyle(MargaretTheme.muted)
        }
        MargaretSection(title: "Talk it through") {
          MargaretField(title: "Your message") {
            TextField("Message", text: $message, axis: .vertical).lineLimit(3...8).focused($editing)
          }
          Toggle("Don’t learn from this conversation", isOn: $excluded).tint(MargaretTheme.ink)
            .disabled(chat?.excluded == 1)
          Button("Ask Margaret") { Task { await send() } }
            .buttonStyle(MargaretButtonStyle()).disabled(
              message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || chat?.channel == "voice" || chat?.historical == 1)
        }
        if let error { MargaretFeedback(text: error) }
        MargaretSection(title: "Prepare a draft") {
          MargaretField(title: "Draft type") {
            MargaretChoice(
              title: "Draft type", value: kind.replacingOccurrences(of: "_", with: " ")
            ) {
              Button("Customer reply") { kind = "customer_reply" }
              Button("Planning note") { kind = "planning_note" }
              Button("Quote description") { kind = "quote_description" }
            }
          }
          Button("Prepare suggested wording") { Task { await prepareDraft() } }
            .buttonStyle(MargaretButtonStyle(primary: false)).disabled(
              message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          if !draft.isEmpty {
            MargaretField(title: "Suggested wording · \(label)") {
              TextField("Draft", text: $draft, axis: .vertical).lineLimit(4...12).textSelection(
                .enabled)
            }
            Text("Review before using. Nothing has been sent or approved.").foregroundStyle(
              MargaretTheme.muted)
            if context.jobId != nil {
              Button("Save as job note") { Task { await saveDraft() } }.buttonStyle(
                MargaretButtonStyle(primary: false))
            }
          }
        }
        if let chat {
          Toggle("Also remove automatically learned memories", isOn: $removeMemories).tint(
            MargaretTheme.ink)
          Button("Delete conversation", role: .destructive) {
            Task {
              await perform {
                let _: LearningOK = try await session.request(
                  "api/conversations/\(chat.id)", method: "DELETE",
                  body: ConversationDeletion(version: chat.version, removeMemories: removeMemories))
                self.chat = nil
                selected = ""
                draft = ""
                try await loadHistory()
              }
            }
          }.buttonStyle(.plain).foregroundStyle(MargaretTheme.danger).frame(minHeight: 44)
        }
      }.disabled(busy)
    }
    .background(MargaretTheme.ground)
    .toolbar(.hidden, for: .navigationBar)
    .task { await reload() }
    .task(id: selected) {
      if chat?.id == selected { return }
      chat = nil
      draft = ""
      excluded = false
      let selection = selected
      if !selection.isEmpty {
        await perform {
          let result: ConversationDetail = try await session.request(
            "api/conversations/\(selection)")
          if selected == selection {
            chat = result
            excluded = result.excluded == 1
          }
        }
      }
    }
  }
  private func loadHistory() async throws {
    history = try await session.request(
      "api/conversations",
      query: context.query + [URLQueryItem(name: "offset", value: String(offset))])
  }
  private func reload() async { await perform { try await loadHistory() } }
  private func send() async {
    editing = false
    let body = LearningMessage(
      message: message, context: context, conversationId: chat?.id, excludeLearning: excluded)
    if requestBody?.message != body.message || requestBody?.conversationId != body.conversationId
      || requestBody?.excludeLearning != body.excludeLearning {
      requestKey = UUID().uuidString
      requestBody = body
    }
    await perform {
      let reply: LearningReply = try await session.request(
        "api/assistant", method: "POST", body: body, key: requestKey)
      let result: ConversationDetail = try await session.request(
        "api/conversations/\(reply.conversationId)")
      selected = result.id
      chat = result
      message = ""
      requestBody = nil
      try await loadHistory()
    }
  }
  private func prepareDraft() async {
    let fingerprint = kind + ":" + message
    if lastDraft != fingerprint {
      lastDraft = fingerprint
      draftKey = UUID().uuidString
    }
    await perform {
      let result: SuggestedDraft = try await session.request(
        "api/drafts", method: "POST",
        body: DraftRequest(context: context, kind: kind, instruction: message), key: draftKey)
      draft = result.text
      draftContext = result.context
    }
  }
  private func saveDraft() async {
    guard let jobId = context.jobId, let draftContext else { return }
    await perform {
      let _: SiteNote = try await session.request(
        "api/jobs/\(jobId)/notes", method: "POST",
        body: SuggestedNote(
          customerId: draftContext.customerId, contextVersion: draftContext.contextVersion,
          text: draft))
      draft = ""
    }
  }
  private func perform(_ action: () async throws -> Void) async {
    guard !busy else { return }
    busy = true
    error = nil
    defer { busy = false }
    do { try await action() } catch is CancellationError {} catch {
      self.error = error.localizedDescription
    }
  }
}
