import SwiftUI

struct DocumentSettingsView: View {
  let workspace: DocumentWorkspace
  @State private var profile: DocumentProfile?
  @State private var rate = "0.00"
  @State private var busy = false
  @State private var error: String?
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss
  private func dismissFocus() { focused = false }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Document details", back: { dismiss() })
      MargaretPage(keyboardActive: focused, dismissKeyboard: dismissFocus) {
        if let profile {
          fields(profile)
        } else if error == nil {
          ProgressView("Loading business details…")
        }
        if let error { MargaretFeedback(text: error) }
      }.disabled(busy)
      if profile != nil {
        MargaretBottomAction {
          Button {
            Task { await save() }
          } label: {
            MargaretActionLabel(title: "Save business details", busy: busy)
          }.disabled(busy || !workspace.owner)
        }
      }
    }
    .tint(MargaretTheme.ink)
    .background(MargaretTheme.ground).toolbar(.hidden, for: .navigationBar)
    .task {
      do {
        try await workspace.settings()
        profile = workspace.profile
        rate = DocumentDisplay.decimal(workspace.profile?.defaultTaxBps ?? 0, places: 2)
      } catch { self.error = error.localizedDescription }
    }
  }
  private func fields(_ current: DocumentProfile) -> some View {
    VStack(spacing: MargaretTheme.gap) {
      Text("These details appear on future documents. Approved PDFs keep their original details.")
        .foregroundStyle(MargaretTheme.muted)
      field("Legal business name", key: \.legalName)
      field("Business address", key: \.address, multiline: true)
      field("Email and phone", key: \.contact)
      MargaretField(title: "VAT registration") {
        Picker("VAT registration", selection: binding(\.vatStatus, fallback: current.vatStatus)) {
          Text("Choose registration status").tag("unconfigured")
          Text("Not VAT registered").tag("not_registered")
          Text("VAT registered").tag("registered")
        }.pickerStyle(.menu)
      }
      if current.vatStatus == "registered" {
        field("VAT registration number", key: \.vatNumber)
        MargaretField(title: "Default VAT rate · %") {
          TextField("0.00", text: $rate).keyboardType(.decimalPad).focused($focused)
        }
      }
      field("Payment and bank details (optional)", key: \.paymentDetails, multiline: true)
      Text("Check the account details carefully. Only the business owner can change them.")
        .font(.footnote).foregroundStyle(MargaretTheme.muted)
    }
    .onChange(of: profile?.vatStatus) { _, status in
      if status != "registered" { profile?.defaultTaxBps = 0 }
    }
  }
  private func binding(_ key: WritableKeyPath<DocumentProfile, String>, fallback: String = "")
    -> Binding<String> {
    Binding(get: { profile?[keyPath: key] ?? fallback }, set: { profile?[keyPath: key] = $0 })
  }
  private func field(
    _ title: String, key: WritableKeyPath<DocumentProfile, String>, multiline: Bool = false
  )
    -> some View {
    MargaretField(title: title) {
      TextField(title, text: binding(key), axis: multiline ? .vertical : .horizontal)
        .lineLimit(multiline ? 3...8 : 1...2).focused($focused)
    }
  }
  private func save() async {
    guard var profile, !busy else { return }
    busy = true
    error = nil
    defer { busy = false }
    do {
      profile.defaultTaxBps =
        profile.vatStatus == "registered" ? try DocumentDisplay.taxRate(rate) : 0
      let result: DocumentProfile = try await workspace.api.request(
        "api/document-profile", method: "PUT", body: profile)
      workspace.profile = result
      dismiss()
    } catch is CancellationError {} catch { self.error = error.localizedDescription }
  }
}
