import SwiftUI

struct DocumentCreditView: View {
  let workspace: DocumentWorkspace
  let invoice: CommercialDocument
  let saved: (CommercialDocument) -> Void
  @State private var issueDate = DocumentDisplay.today
  @State private var reason = ""
  @State private var busy = false
  @State private var unknown = false
  @State private var error: String?
  @State private var operation = UUID().uuidString.lowercased()
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss
  private func dismissFocus() { focused = false }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Full credit note", close: { dismiss() }, disabled: busy)
      MargaretPage(keyboardActive: focused, dismissKeyboard: dismissFocus) {
        MargaretSection(title: invoice.number ?? "Invoice") {
          Text(invoice.snapshot.customer.name)
          Text(DocumentDisplay.money(invoice.snapshot.total, currency: invoice.snapshot.currency))
            .font(.title2)
          Text(
            "This reverses the full invoice. Its original PDF stays unchanged. "
              + "Review and approve the credit note separately."
          )
          .foregroundStyle(MargaretTheme.muted)
        }
        MargaretField(title: "Issue date · YYYY-MM-DD") {
          TextField("YYYY-MM-DD", text: $issueDate).focused($focused)
        }
        MargaretField(title: "Reason for the credit") {
          TextField("Explain the correction", text: $reason, axis: .vertical).lineLimit(3...8)
            .focused($focused)
        }
        if let error { MargaretFeedback(text: error) }
      }.disabled(busy || unknown)
      MargaretBottomAction {
        Button {
          Task { await save() }
        } label: {
          MargaretActionLabel(
            title: unknown ? "Retry safely" : "Save credit note draft", busy: busy)
        }.disabled(busy || reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
    .tint(MargaretTheme.ink).background(MargaretTheme.ground)
    .interactiveDismissDisabled(busy)
  }
  private func save() async {
    guard !busy else { return }
    busy = true
    error = nil
    focused = false
    defer { busy = false }
    do {
      let result: CommercialDocument = try await workspace.api.request(
        "api/documents/\(invoice.id)/credit", method: "POST",
        body: CreditDocumentInput(operation: operation, issueDate: issueDate, reason: reason))
      saved(result)
    } catch is CancellationError {} catch {
      unknown = (error as? DocumentServiceFailure).map { !(400..<500).contains($0.status) } ?? true
      self.error =
        unknown
        ? "The save could not be confirmed. Retry safely or check Documents."
        : error.localizedDescription
    }
  }
}
private struct CreditDocumentInput: Encodable {
  let operation: String
  let issueDate: String
  let reason: String
}
