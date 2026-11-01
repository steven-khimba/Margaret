import SwiftUI

struct JobView: View {
    var store: MargaretStore
    let job: Job
    @State private var notes: [SiteNote] = []
    @State private var text = ""
    @State private var error: String?
    @State private var saving = false
    @State private var loading = true
    @FocusState private var editingNote: Bool

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            notes = try await store.notes(jobID: job.id)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await store.saveNote(jobID: job.id, text: text)
            text = ""
            editingNote = false
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(job.title).font(.title2.weight(.bold))
                    JobStatus(status: job.status)
                }
                .padding(.vertical, 6)
                Label(job.customer, systemImage: "person")
                Label(job.site.isEmpty ? "Address to be confirmed" : job.site,
                      systemImage: "mappin.and.ellipse")
                    .foregroundStyle(.secondary)
            }
            Section {
                if loading {
                    ProgressView("Loading notes…")
                } else if notes.isEmpty {
                    Text("Measurements, materials, the details you’ll need later.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(notes) { note in
                    Text(note.body)
                        .padding(.vertical, 6)
                        .textSelection(.enabled)
                }
            } header: {
                Text("Notes").textCase(nil)
            }
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 120)
                    .accessibilityLabel("Site note")
                    .focused($editingNote)
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        if saving { ProgressView() }
                        Text(saving ? "Saving…" : "Save note")
                    }
                    .frame(maxWidth: .infinity)
                }
                .modifier(MargaretPrimaryButton())
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || saving)
                .padding(.vertical, 4)
            } header: {
                Text("Site note").textCase(nil)
            }
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Job details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editingNote = false }
            }
        }
        .task { await load() }
    }
}
