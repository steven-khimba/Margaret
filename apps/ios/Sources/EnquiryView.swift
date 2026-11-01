import SwiftUI

struct EnquiryView: View {
  var store: MargaretStore
  var onCreated: (Job) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var saving = false
  @State private var saved = false

  private var canSave: Bool {
    !store.memory.enquiry.customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !store.memory.enquiry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !saving
  }

  private func save() async {
    saving = true
    error = nil
    defer { saving = false }
    let draft = store.memory.enquiry
    do {
      let job = try await store.createEnquiry(
        customer: draft.customer, title: draft.title, site: draft.site)
      store.memory.enquiry = EnquiryDraft()
      saved = true
      onCreated(job)
      dismiss()
    } catch is CancellationError {
      // The previous account's view no longer owns this request.
    } catch {
      self.error =
        "I couldn’t confirm that saved. Your details are still here. Check your jobs before trying again."
    }
  }

  var body: some View {
    @Bindable var memory = store.memory
    NavigationStack {
      Form {
        Section {
          TextField(
            "Who’s it for?", text: $memory.enquiry.customer,
            prompt: Text("Who’s it for?").foregroundColor(Color(uiColor: .secondaryLabel))
          )
          .textContentType(.name)
          .accessibilityLabel("Who’s it for?")
          .accessibilityIdentifier("job-customer")
          TextField(
            "What needs doing?", text: $memory.enquiry.title,
            prompt: Text("What needs doing?").foregroundColor(Color(uiColor: .secondaryLabel)),
            axis: .vertical
          )
          .lineLimit(2...5)
          .accessibilityLabel("What needs doing?")
          .accessibilityIdentifier("job-title")
          TextField(
            "Site address (optional)", text: $memory.enquiry.site,
            prompt: Text("Address, if known").foregroundColor(Color(uiColor: .secondaryLabel)),
            axis: .vertical
          )
          .textContentType(.fullStreetAddress)
          .lineLimit(2...3)
          .accessibilityLabel("Site address (optional)")
        }
        .disabled(saving)
        if let error {
          Section {
            Label(error, systemImage: "exclamationmark.circle")
            Button("Check saved jobs") {
              Task {
                await store.refresh()
                if store.error == nil { dismiss() }
              }
            }.disabled(store.loading || saving)
          }
        }
        if let warning = memory.storageWarning {
          Section { Label(warning, systemImage: "exclamationmark.circle") }
        }
        Section {
          Button {
            Task { await save() }
          } label: {
            HStack {
              if saving { ProgressView() }
              Text(saving ? "Saving…" : "Save job")
            }
            .frame(maxWidth: .infinity, minHeight: 44)
          }
          .modifier(MargaretPrimaryButton())
          .disabled(!canSave)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets())
        } footer: {
          if memory.storageWarning == nil && !memory.enquiry.isEmpty {
            Text("Your draft stays here if you need to come back.")
          }
        }
      }
      .formStyle(.grouped)
      .navigationTitle("Add a job")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }.disabled(saving)
        }
      }
      .interactiveDismissDisabled(saving)
      .sensoryFeedback(.success, trigger: saved)
    }
  }
}
