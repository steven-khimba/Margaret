import SwiftUI

private struct LinkableJob: Decodable {
  let id: String
  let version: Int
  let customerID: String
  enum CodingKeys: String, CodingKey {
    case id, version
    case customerID = "customer_id"
  }
}
private struct CustomerLinkRequest: Encodable {
  let customerId: String
  let version: Int
}
private struct CustomerLinkResult: Decodable { let linked: Bool }
struct CustomerLinkView: View {
  let store: MargaretStore
  let job: Job
  @Environment(\.dismiss) private var dismiss
  @State private var customers: [CustomerRecord] = []
  @State private var detail: LinkableJob?
  @State private var selected = ""
  @State private var error: String?
  @State private var busy = false
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Change linked customer", close: { dismiss() })
      MargaretPage {
        Text(job.title).font(.headline)
        MargaretField(title: "Link this job to") {
          MargaretChoice(
            title: "Link this job to",
            value: customers.first { $0.id == selected }?.label ?? "Choose a customer"
          ) {
            ForEach(customers) { customer in Button(customer.label) { selected = customer.id } }
          }
        }
        Text(
          "Changing the customer starts fresh job memory and clears its unsaved note. "
            + "Existing learned details require review and stay out of the new customer’s context."
        )
        .foregroundStyle(MargaretTheme.muted)
        if let error { MargaretFeedback(text: error) }
      }
      MargaretBottomAction {
        Button("Confirm customer link") { Task { await link() } }.disabled(
          busy || selected.isEmpty || selected == detail?.customerID)
      }
    }
    .background(MargaretTheme.ground)
    .task {
      do {
        customers = try await store.session.request("api/customers")
        detail = try await store.session.request("api/jobs/\(job.id)")
        selected = detail?.customerID ?? ""
      } catch { self.error = error.localizedDescription }
    }
  }
  private func link() async {
    guard let detail else { return }
    busy = true
    error = nil
    defer { busy = false }
    do {
      let _: CustomerLinkResult = try await store.session.request(
        "api/jobs/\(job.id)/customer", method: "POST",
        body: CustomerLinkRequest(customerId: selected, version: detail.version))
      store.memory.notes[job.id] = nil
      await store.refresh()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
