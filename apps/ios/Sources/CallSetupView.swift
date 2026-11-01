import SwiftUI

struct CallSetupView: View {
  let store: MargaretStore
  @Environment(\.dismiss) private var dismiss
  @State private var customers: [CustomerRecord] = []
  @State private var label = "Business-wide"
  @State private var context = LearningSelection()
  @State private var excluded = false
  @State private var ready = false
  @State private var unavailable = false
  @State private var calling = false
  @State private var error: String?
  private var api: VoiceAPI {
    var api = store.session.voiceAPI()
    api.context = context
    api.excludeLearning = excluded
    return api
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
            MargaretChoice(title: "Talk about", value: label) {
              Button("Business-wide") {
                label = "Business-wide"
                context = LearningSelection()
              }
              ForEach(customers) { customer in
                Button(customer.label) {
                  label = customer.label
                  context = LearningSelection(customerId: customer.id)
                }
              }
              ForEach(store.jobs) { job in
                Button("\(job.customer) · \(job.title)") {
                  label = "\(job.customer) · \(job.title)"
                  context = .job(job)
                }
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
