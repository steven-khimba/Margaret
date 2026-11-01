import SwiftUI

struct CallSetupView: View {
  let store: MargaretStore
  @Environment(\.dismiss) private var dismiss
  @State private var customers: [CustomerRecord] = []
  @State private var selected = "business"
  @State private var excluded = false
  @State private var ready = false
  @State private var unavailable = false
  @State private var calling = false
  @State private var error: String?
  private var api: VoiceAPI {
    var api = store.session.voiceAPI()
    if selected.hasPrefix("job:") {
      api.context = LearningSelection(jobId: String(selected.dropFirst(4)))
    }
    if selected.hasPrefix("customer:") {
      api.context = LearningSelection(customerId: String(selected.dropFirst(9)))
    }
    api.excludeLearning = excluded
    return api
  }
  private var selectedLabel: String {
    if selected.hasPrefix("customer:") {
      return customers.first { "customer:\($0.id)" == selected }?.label ?? "Customer"
    }
    if selected.hasPrefix("job:") {
      return store.jobs.first { "job:\($0.id)" == selected }.map { "\($0.customer) · \($0.title)" }
        ?? "Job"
    }
    return "Business-wide"
  }
  var body: some View {
    if unavailable {
      CallView(api: store.session.voiceAPI())
    } else if calling {
      CallView(api: api)
    } else {
      VStack(spacing: 0) {
        MargaretHeader(title: "Call Margaret", close: { dismiss() })
        MargaretPage {
          MargaretField(title: "Talk about") {
            MargaretChoice(title: "Talk about", value: selectedLabel) {
              Button("Business-wide") { selected = "business" }
              ForEach(customers) { customer in
                Button(customer.label) { selected = "customer:\(customer.id)" }
              }
              ForEach(store.jobs) { job in
                Button("\(job.customer) · \(job.title)") { selected = "job:\(job.id)" }
              }
            }
          }
          Text(
            "Each call stays with the selected customer or job. Start a separate call to switch customers."
          ).foregroundStyle(MargaretTheme.muted)
          Toggle("Don’t learn from this call", isOn: $excluded).tint(MargaretTheme.ink)
          Text("When learning is enabled, call transcripts stay until you delete them.")
            .foregroundStyle(MargaretTheme.muted)
          if let error { MargaretFeedback(text: error) }
        }
        MargaretBottomAction { Button("Start call") { calling = true }.disabled(!ready) }
      }
      .background(MargaretTheme.ground)
      .task {
        do {
          guard try await store.session.voiceAPI().available() else {
            unavailable = true
            return
          }
          customers = try await store.session.request("api/customers")
          ready = true
        } catch { self.error = error.localizedDescription }
      }
    }
  }
}
