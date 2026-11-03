import SwiftUI

struct CustomerRecordView: View {
  @State private var details: CustomerDetails
  @State private var editing: CustomerRecord?
  @State private var actionError: String?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @Environment(\.dynamicTypeSize) private var typeSize
  init(store: MargaretStore, job: Job) {
    _details = State(initialValue: CustomerDetails(workspace: store, job: job))
  }
  init(details: CustomerDetails) { _details = State(initialValue: details) }
  private var currentContext: LearningSelection {
    .job(details.workspace.jobs.first(where: { $0.id == details.job.id }) ?? details.job)
  }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Customer record", close: { dismiss() }, busy: details.loading)
      MargaretPage {
        if let customer = details.customer {
          Text(customer.name).font(.title.weight(.semibold))
            .accessibilityAddTraits(.isHeader).textSelection(.enabled)
          customerInfo(customer)
          contactActions(customer)
        }
        if let error = details.error {
          MargaretFeedback(text: error)
          Button("Reload customer details") { Task { await details.load() } }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
            .disabled(details.loading)
        }
        if let actionError { MargaretFeedback(text: actionError) }
      }
      if details.canEdit {
        MargaretBottomAction {
          Button("Update customer details", systemImage: "pencil") { editing = details.customer }
            .disabled(details.loading)
        }
      }
    }
    .foregroundStyle(MargaretTheme.ink).background(MargaretTheme.ground)
    .task { await details.load() }
    .margaretSheet(item: $editing) { customer in
      CustomerEditView(details: details, customer: customer).presentationDetents([.large])
    }
    .onChange(of: currentContext) { _, context in
      if context != .job(details.job) { dismiss() }
    }
  }
  private func customerInfo(_ customer: CustomerRecord) -> some View {
    VStack(alignment: .leading, spacing: 24) {
      detail("Phone", value: customer.phone ?? "", empty: "No phone number saved")
      detail("Email", value: customer.email, empty: "No email saved")
      detail("Address", value: customer.site, empty: "No customer address saved")
    }
  }
  private func detail(_ title: String, value: String, empty: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.subheadline).foregroundStyle(MargaretTheme.muted)
      Text(value.isEmpty ? empty : value).textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .combine)
  }
  private func contactActions(_ customer: CustomerRecord) -> some View {
    VStack(spacing: 12) {
      let layout = typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
      layout {
        Button("Call", systemImage: "phone") { open(CustomerContact.call(customer.phone ?? "")) }
          .accessibilityLabel("Call customer")
          .disabled(CustomerContact.call(customer.phone ?? "") == nil)
        Button("WhatsApp", systemImage: "message") { open(CustomerContact.whatsapp(customer.phone ?? "")) }
          .accessibilityLabel("WhatsApp customer")
          .disabled(CustomerContact.whatsapp(customer.phone ?? "") == nil)
      }
      Button("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") {
        if #available(iOS 18.4, *) {
          open(CustomerContact.directions(customer.site), fallback: Eircode.mapsURL(address: customer.site))
        } else {
          open(Eircode.mapsURL(address: customer.site))
        }
      }
      .accessibilityHint("Opens directions in your default navigation app")
      .disabled(customer.site.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
  }
  private func open(_ url: URL?, fallback: URL? = nil) {
    guard let url else { return }
    actionError = nil
    openURL(url) { accepted in
      if !accepted {
        if let fallback {
          open(fallback)
        } else {
          actionError = "This action isn’t available on this device."
        }
      }
    }
  }
}
