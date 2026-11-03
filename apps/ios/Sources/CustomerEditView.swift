import SwiftUI

struct CustomerEditView: View {
  @Bindable var details: CustomerDetails
  @State private var draft: CustomerDraft
  @State private var original: CustomerDraft
  @State private var showLink = false
  @FocusState private var focused: String?
  @Environment(\.dismiss) private var dismiss
  private struct FocusRevision: Equatable {
    let field: String?
    let address: String
  }
  init(details: CustomerDetails, customer: CustomerRecord) {
    self.details = details
    _draft = State(initialValue: CustomerDraft(customer))
    _original = State(initialValue: CustomerDraft(customer))
  }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Update customer", close: { dismiss() }, disabled: details.saving)
      ScrollViewReader { proxy in
        MargaretPage(keyboardActive: focused != nil, dismissKeyboard: { focused = nil }, content: {
          MargaretField(title: "Name") {
            TextField("Customer name", text: $draft.name).textContentType(.name)
              .focused($focused, equals: "name").accessibilityIdentifier("customer-name")
          }.id("name")
          MargaretField(title: "Phone · optional") {
            TextField("Phone number", text: $draft.phone).keyboardType(.phonePad)
              .textContentType(.telephoneNumber).focused($focused, equals: "phone")
              .accessibilityIdentifier("customer-phone")
          }.id("phone")
          MargaretField(title: "Email · optional") {
            TextField("Email address", text: $draft.email).keyboardType(.emailAddress)
              .textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
              .focused($focused, equals: "email").accessibilityIdentifier("customer-email")
          }.id("email")
          MargaretField(title: "Customer address · optional") {
            TextField("Full address, including Eircode", text: $draft.site, axis: .vertical)
              .textContentType(.fullStreetAddress).lineLimit(focused == "address" ? 1...2 : 3...6)
              .focused($focused, equals: "address").accessibilityIdentifier("customer-address")
          }
          .padding(.bottom, focused == "address" ? MargaretTheme.margin : 0)
          .id("address")
          Text("Existing jobs keep their own saved address.")
            .font(.footnote).foregroundStyle(MargaretTheme.muted)
          if let error = details.error { MargaretFeedback(text: error) }
          if details.requiresReload {
            Button("Reload saved details") {
              Task {
                await details.load()
                if let customer = details.customer {
                  draft = CustomerDraft(customer)
                  original = draft
                }
              }
            }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
          }
          if details.isOwner {
            Button("Link a different customer") { showLink = true }
              .buttonStyle(MargaretButtonStyle(primary: false))
          }
        })
        .disabled(details.saving || details.loading)
        .task(id: FocusRevision(field: focused, address: draft.site)) {
          guard let focused else { return }
          do {
            try await Task.sleep(for: .milliseconds(350))
            try Task.checkCancellation()
            proxy.scrollTo(focused, anchor: .bottom)
          } catch {}
        }
      }
      if focused == nil {
        MargaretBottomAction {
          Button {
            Task { if await details.save(draft) { dismiss() } }
          } label: { MargaretActionLabel(title: "Save customer details", busy: details.saving) }
          .disabled(details.saving || details.loading || details.requiresReload || draft == original)
        }
      }
    }
    .foregroundStyle(MargaretTheme.ink).background(MargaretTheme.ground)
    .interactiveDismissDisabled(details.saving)
    .margaretSheet(isPresented: $showLink) { CustomerLinkView(store: details.workspace, job: details.job) }
    .onAppear { details.error = nil }
  }
}
