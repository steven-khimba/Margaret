import SwiftUI

struct DocumentSettingsView: View {
  let workspace: DocumentWorkspace
  @State private var profile: DocumentProfile?
  @State private var rate = "0.00"
  @State private var busy = false
  @State private var loading = true
  @State private var legacyContact = false
  @State private var error: String?
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize
  private func dismissFocus() { focused = false }

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Business details", back: { dismiss() }, disabled: busy, busy: loading)
      MargaretPage(keyboardActive: focused, dismissKeyboard: dismissFocus) {
        if let profile { fields(profile) }
        if profile == nil, let error {
          MargaretFeedback(text: error)
          Button("Try again") { Task { await load() } }
            .buttonStyle(MargaretButtonStyle(primary: false))
            .disabled(loading)
        }
      }
      .disabled(busy || !workspace.owner)
      if profile != nil, !focused {
        MargaretBottomAction {
          VStack(alignment: .leading, spacing: 12) {
            if let error {
              MargaretFeedback(text: error).accessibilityIdentifier("business-details-error")
            }
            if !workspace.owner { Text("Only the business owner can change these details.") }
            Button {
              Task { await save() }
            } label: {
              MargaretActionLabel(
                title: typeSize.isAccessibilitySize ? "Save" : "Save business details", busy: busy)
            }
            .accessibilityLabel(busy ? "Saving…" : "Save business details")
            .disabled(busy || !workspace.owner)
          }
        }
      }
    }
    .tint(MargaretTheme.ink)
    .background(MargaretTheme.ground).toolbar(.hidden, for: .navigationBar)
    .presentationDetents([.large])
    .interactiveDismissDisabled(busy)
    .task { if profile == nil { await load() } }
  }

  private func fields(_ current: DocumentProfile) -> some View {
    VStack(alignment: .leading, spacing: MargaretTheme.gap) {
      Text("For new customer documents.").foregroundStyle(MargaretTheme.muted)
      field("Legal business name", text: binding(\.legalName))
      field("Business address", text: binding(\.address), multiline: true)
      MargaretSection(title: "Contact details") {
        field("Display email", text: optionalBinding(\.displayEmail), keyboard: .emailAddress)
        Text("The email customers see on your documents. Your sign-in email stays the same.")
          .font(.footnote).foregroundStyle(MargaretTheme.muted)
        field("Phone", text: optionalBinding(\.phone), keyboard: .phonePad)
        if legacyContact {
          field("Additional contact details", text: binding(\.contact), multiline: true)
          Text(
            "Previously saved contact details. Clear these if you have moved them to the fields above."
          )
          .font(.footnote).foregroundStyle(MargaretTheme.muted)
        }
      }
      MargaretSection(title: "VAT") {
        MargaretField(title: "VAT registration") {
          Picker("VAT registration", selection: binding(\.vatStatus)) {
            Text("Choose registration status").tag("unconfigured")
            Text("Not VAT registered").tag("not_registered")
            Text("VAT registered").tag("registered")
          }.pickerStyle(.menu)
        }
        if current.vatStatus == "registered" {
          field("VAT registration number", text: binding(\.vatNumber))
          field("Default VAT rate · %", text: $rate, keyboard: .decimalPad)
        }
      }
      MargaretSection(title: "Payment and terms") {
        field("Payment details", text: binding(\.paymentDetails), multiline: true)
        Text(
          "Bank or payment instructions to show on your documents. Check account details carefully."
        )
        .font(.footnote).foregroundStyle(MargaretTheme.muted)
        field("Default terms", text: optionalBinding(\.terms), multiline: true)
        Text("Edit these terms in each new draft. Approved PDFs stay unchanged.")
          .font(.footnote).foregroundStyle(MargaretTheme.muted)
      }
    }
  }

  private func binding(_ key: WritableKeyPath<DocumentProfile, String>) -> Binding<String> {
    Binding(get: { profile?[keyPath: key] ?? "" }, set: { profile?[keyPath: key] = $0 })
  }
  private func optionalBinding(_ key: WritableKeyPath<DocumentProfile, String?>) -> Binding<String> {
    Binding(get: { profile?[keyPath: key] ?? "" }, set: { profile?[keyPath: key] = $0 })
  }
  private func field(
    _ title: String, text: Binding<String>, multiline: Bool = false,
    keyboard: UIKeyboardType = .default
  ) -> some View {
    MargaretField(title: title) {
      TextField(title, text: text, axis: multiline ? .vertical : .horizontal)
        .accessibilityIdentifier(
          title == "Default VAT rate · %" ? "business-vat-rate" : "business-field-" + title
        )
        .lineLimit(multiline ? 3...8 : 1...2).focused($focused)
        .keyboardType(keyboard)
        .textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences)
        .autocorrectionDisabled(keyboard != .default)
        .padding(.trailing, multiline ? 0 : 44)
        .overlay(alignment: .trailing) {
          if !multiline, !text.wrappedValue.isEmpty {
            Button {
              text.wrappedValue = ""
            } label: {
              Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
            }
            .buttonStyle(.plain).foregroundStyle(MargaretTheme.muted)
            .accessibilityLabel("Clear " + title.lowercased())
            .accessibilityIdentifier(
              "clear-"
                + (title == "Default VAT rate · %"
                  ? "business-vat-rate" : "business-field-" + title))
          }
        }
    }
  }
  private func load() async {
    loading = true
    error = nil
    defer { loading = false }
    do {
      let result: DocumentProfile = try await workspace.api.request("api/document-profile")
      guard !Task.isCancelled else { return }
      profile = result
      legacyContact = !result.contact.isEmpty
      rate = DocumentDisplay.decimal(result.defaultTaxBps, places: 2)
    } catch is CancellationError {} catch is URLError {
      error = "Couldn’t load business details. Check your connection and try again."
    } catch { self.error = error.localizedDescription }
  }
  private func save() async {
    guard let profile, !busy, workspace.owner else { return }
    busy = true
    error = nil
    defer { busy = false }
    do {
      let input = try profile.preparedForSave(rate: rate)
      let result: DocumentProfile = try await workspace.api.request(
        "api/document-profile", method: "PUT", body: input)
      workspace.profile = result
      dismiss()
    } catch is CancellationError {} catch is URLError {
      error =
        "Couldn’t confirm the save. Check your connection, then reopen business details to check what was saved."
    } catch { self.error = error.localizedDescription }
  }
}
