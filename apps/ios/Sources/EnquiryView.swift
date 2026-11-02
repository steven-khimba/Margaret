import SwiftUI

struct EnquiryView: View {
  var store: MargaretStore
  var onCreated: (Job) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var saving = false
  @State private var saved = false
  @State private var addressLookup = AddressLookupState()
  @State private var customers: [CustomerRecord] = []
  @State private var customerId = ""
  @FocusState private var focusedField: AddressFocus?

  private var canSave: Bool {
    !store.memory.enquiry.customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !store.memory.enquiry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !saving && !addressLookup.busy
  }

  private func save() async {
    saving = true
    error = nil
    defer { saving = false }
    let draft = store.memory.enquiry
    do {
      let job = try await store.createEnquiry(
        customer: draft.customer, title: draft.title, site: draft.site,
        scheduledAt: draft.scheduledAt,
        customerId: customerId.isEmpty ? nil : customerId)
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

  private func dismissKeyboard() { focusedField = nil }

  var body: some View {
    @Bindable var memory = store.memory
    VStack(spacing: 0) {
      MargaretHeader(title: "Add a job", close: { dismiss() }, disabled: saving)
      AddressPage(
        focus: focusedField, address: memory.enquiry.site, dismissKeyboard: dismissKeyboard
      ) {
        VStack(alignment: .leading, spacing: 20) {
          MargaretField(title: "Customer record") {
            MargaretChoice(
              title: "Customer record",
              value: customers.first { $0.id == customerId }?.label ?? "Create a separate customer"
            ) {
              Button("Create a separate customer") {
                customerId = ""
                memory.enquiry.site = ""
              }
              ForEach(customers) { customer in
                Button(customer.label) {
                  customerId = customer.id
                  memory.enquiry.customer = customer.name
                  memory.enquiry.site = customer.site
                }
              }
            }
          }

          MargaretField(title: "Who’s it for?") {
            TextField(
              "Who’s it for?", text: $memory.enquiry.customer,
              prompt: Text("Customer name").foregroundStyle(MargaretTheme.muted)
            )
            .textContentType(.name)
            .accessibilityLabel("Who’s it for?")
            .accessibilityIdentifier("job-customer")
            .focused($focusedField, equals: .customer)
            .disabled(!customerId.isEmpty)
          }
          MargaretField(title: "What needs doing?") {
            TextField(
              "What needs doing?", text: $memory.enquiry.title,
              prompt: Text("A few words about the job").foregroundStyle(MargaretTheme.muted),
              axis: .vertical
            )
            .lineLimit(2...5)
            .accessibilityLabel("What needs doing?")
            .accessibilityIdentifier("job-title")
            .focused($focusedField, equals: .title)
          }
          AddressFields(
            site: $memory.enquiry.site,
            identity: customerId + "|" + memory.enquiry.customer, focus: $focusedField,
            lookup: addressLookup)
          ScheduleFields(
            planned: Binding(
              get: { memory.enquiry.scheduledAt != nil },
              set: {
                memory.enquiry.scheduledAt =
                  $0 ? JobDate.string(Date().addingTimeInterval(3600)) : nil
              }),
            date: Binding(
              get: { JobDate.parse(memory.enquiry.scheduledAt) ?? Date().addingTimeInterval(3600) },
              set: { memory.enquiry.scheduledAt = JobDate.string($0) }))

        }
        .disabled(saving)
        if let error {
          MargaretFeedback(text: error)
          Button("Check saved jobs") {
            Task {
              await store.refresh()
              if store.error == nil { dismiss() }
            }
          }
          .buttonStyle(MargaretButtonStyle(primary: false))
          .disabled(store.loading || saving)
        }
        if let warning = memory.storageWarning { MargaretFeedback(text: warning) }
        Button {
          Task { await save() }
        } label: {
          MargaretActionLabel(title: "Save job", busy: saving)
        }
        .accessibilityIdentifier("save-job")
        .buttonStyle(MargaretButtonStyle())
        .disabled(!canSave)
        if memory.storageWarning == nil && !memory.enquiry.isEmpty {
          Text("Your draft stays here if you need to come back.")
            .font(.footnote).foregroundStyle(MargaretTheme.muted)
        }
      }
    }
    .background(MargaretTheme.ground)
    .interactiveDismissDisabled(saving)
    .task {
      do { customers = try await store.session.request("api/customers") } catch {
        self.error = "Existing customers could not be loaded. Reopen this form to try again."
      }
    }
    .sensoryFeedback(.success, trigger: saved)
  }
}
