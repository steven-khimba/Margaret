import SwiftUI

struct EnquiryView: View {
    var store: MargaretStore
    @Environment(\.dismiss) private var dismiss
    @State private var customer = ""
    @State private var title = ""
    @State private var site = ""
    @State private var error: String?
    @State private var saving = false

    private var canSave: Bool {
        !customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !saving
    }

    private func save() async {
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await store.createEnquiry(customer: customer, title: title, site: site)
            await store.refresh()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Customer", text: $customer)
                        .textContentType(.name)
                    TextField("Work requested", text: $title, axis: .vertical)
                        .lineLimit(1...4)
                    TextField("Site address", text: $site, axis: .vertical)
                        .textContentType(.fullStreetAddress)
                        .lineLimit(1...3)
                } footer: {
                    Text("Customer and work requested are required. You can add the site address later.")
                }
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    Button {
                        Task { await save() }
                    } label: {
                        HStack {
                            if saving { ProgressView() }
                            Text(saving ? "Saving…" : "Save enquiry")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .modifier(MargaretPrimaryButton())
                    .disabled(!canSave)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New enquiry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }
}
