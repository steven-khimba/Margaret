import SwiftUI

struct ForgetMemoriesControl: View {
  let model: ForgetMemoriesModel
  let business: String
  @State private var confirming = false

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Button(role: .destructive) {
        confirming = true
      } label: {
        MargaretActionLabel(
          title: "Forget memories", busy: model.busy, activityLabel: "Forgetting…"
        )
        .frame(minHeight: 44).contentShape(Rectangle())
      }
      .buttonStyle(.plain).foregroundStyle(MargaretTheme.danger)
      .disabled(model.busy)
      .accessibilityIdentifier("forget-memories")
      if let error = model.error { MargaretFeedback(text: error) }
      if model.forgotten { MargaretFeedback(text: "Memories forgotten.", success: true) }
    }
    .alert(
      "Forget saved memories for \(business)?", isPresented: $confirming
    ) {
      Button("Forget memories", role: .destructive) { Task { await model.forget() } }
        .accessibilityIdentifier("confirm-forget-memories")
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        "This clears saved memories for the whole business, including customers and jobs. "
          + "Jobs, notes and conversation history are kept."
      )
    }
  }
}

@MainActor @Observable final class ForgetMemoriesModel {
  let api: DocumentAPI
  var busy = false
  var error: String?
  var forgotten = false
  private var operation = UUID().uuidString.lowercased()
  init(api: DocumentAPI) { self.api = api }

  func forget() async {
    guard !busy else { return }
    busy = true
    error = nil
    forgotten = false
    defer { busy = false }
    do {
      let result: ForgetMemoriesResult = try await api.request(
        "api/learning/forget", method: "POST", body: ["operation": operation])
      guard result.succeeded, result.forgotten >= 0 else { throw SessionError.request }
      forgotten = true
      operation = UUID().uuidString.lowercased()
    } catch is CancellationError {} catch {
      self.error = "Couldn’t confirm that memories were forgotten. Try again to retry safely."
    }
  }
}
private struct ForgetMemoriesResult: Decodable {
  enum CodingKeys: String, CodingKey { case succeeded = "ok", forgotten }
  let succeeded: Bool
  let forgotten: Int
}
