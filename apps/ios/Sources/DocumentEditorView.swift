import SwiftUI

struct DocumentEditorView: View {
  let workspace: DocumentWorkspace
  let job: Job
  let editing: CommercialDocument?
  let saved: (CommercialDocument) -> Void
  var cancelled: (() -> Void)?
  @State var input: DocumentWrite
  @State private var busy = false
  @State private var uploading = false
  @State private var error: String?
  @State private var lastAttempt: Data?
  @State private var unknown = false
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss
  private func close() { if let cancelled { cancelled() } else { dismiss() } }
  private func dismissFocus() { focused = false }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(
        title: editing == nil ? "New document" : "Edit draft", close: close,
        disabled: busy || uploading)
      MargaretPage(keyboardActive: focused, dismissKeyboard: dismissFocus) {
        MargaretSection(title: job.customer) {
          Text(job.title).foregroundStyle(MargaretTheme.muted)
        }
        if editing == nil {
          MargaretField(title: "Document type") {
            Picker("Document type", selection: $input.kind) {
              Text("Estimate").tag("estimate")
              Text("Quotation").tag("quote")
              Text("Invoice").tag("invoice")
            }.pickerStyle(.menu)
          }
        }
        fields
        MargaretSection(title: "Line items — prices before VAT") {
          ForEach($input.lines) { $line in DocumentLineFields(line: $line, focused: $focused) }
          if input.lines.count < 50 {
            Button("Add a line", systemImage: "plus") { input.lines.append(DocumentLineInput()) }
              .buttonStyle(MargaretButtonStyle(primary: false))
          }
          if input.lines.count > 1 {
            Button("Remove last line", role: .destructive) { input.lines.removeLast() }
              .buttonStyle(MargaretButtonStyle(primary: false))
          }
          Text(
            "VAT uses your business settings unless a rate is entered on a line. Totals appear after saving."
          )
          .font(.footnote).foregroundStyle(MargaretTheme.muted)
        }
        if input.kind != "invoice" { photoFields }
        supportingFiles
        textField("Notes and terms", text: $input.notes, multiline: true)
      }
      .disabled(busy || unknown || uploading)
      MargaretBottomAction {
        VStack(alignment: .leading, spacing: 12) {
          if let error {
            MargaretFeedback(text: error).accessibilityIdentifier("document-save-error")
          }
          Button {
            Task { await save() }
          } label: {
            MargaretActionLabel(title: unknown ? "Retry save" : "Save draft", busy: busy)
          }.disabled(busy || uploading)
        }
      }
    }
    .tint(MargaretTheme.ink)
    .background(MargaretTheme.ground)
    .interactiveDismissDisabled(busy || uploading)
    .onChange(of: focused) { _, editing in
      if editing && !unknown { error = nil }
    }
    .onChange(of: input.kind) { _, kind in if kind == "invoice" { input.photos = [] } }
  }
  @ViewBuilder private var supportingFiles: some View {
    if let files = input.attachments, !files.isEmpty {
      MargaretSection(title: "Supporting files") {
        ForEach(files, id: \.fileId) { file in
          Text(input.attachmentNames[file.fileId] ?? "Attached file")
          Button("Remove from this document") { input.attachments?.removeAll { $0.fileId == file.fileId } }
            .buttonStyle(MargaretButtonStyle(primary: false, compact: true))
        }
        Text("The originals stay in the job note.").font(.callout).foregroundStyle(MargaretTheme.muted)
      }
    }
  }
  private var fields: some View {
    VStack(spacing: MargaretTheme.gap) {
      textField("Customer billing address", text: $input.billToAddress, multiline: true)
      textField("Customer VAT number (optional)", text: $input.customerVatNumber)
      textField("Issue date · YYYY-MM-DD", text: $input.issueDate)
      optionalDate("Supply date · YYYY-MM-DD", value: $input.supplyDate)
      optionalDate("Due date · YYYY-MM-DD (optional)", value: $input.dueDate)
      textField("Work to be done", text: $input.workDescription, multiline: true)
    }
  }
  private var photoFields: some View {
    MargaretSection(title: "Work photos · up to 6") {
      ForEach($input.photos) { $photo in
        VStack(alignment: .leading, spacing: 8) {
          DocumentAssetView(api: workspace.api, id: photo.id)
          Text("Photo \((input.photos.firstIndex { $0.id == photo.id } ?? 0) + 1) uploaded")
            .font(.subheadline).foregroundStyle(MargaretTheme.muted)
          textField("Photo caption", text: $photo.caption)
          Button("Remove photo") { input.photos.removeAll { $0.id == photo.id } }
            .buttonStyle(MargaretButtonStyle(primary: false))
        }
      }
      if input.photos.count < 6 {
        DocumentPhotoPicker(title: "Choose a work photo") { data, operation in
          uploading = true
          defer { uploading = false }
          let asset = try await workspace.api.upload(
            data, purpose: "photo", context: input.context, operation: operation)
          if !input.photos.contains(where: { $0.id == asset.id }) {
            input.photos.append(DocumentPhotoInput(id: asset.id, caption: ""))
          }
        }
      }
      Text("These photos are kept with \(job.customer)’s job and embedded in this PDF.")
        .font(.footnote).foregroundStyle(MargaretTheme.muted)
    }
  }
  private func textField(_ title: String, text: Binding<String>, multiline: Bool = false)
    -> some View {
    MargaretField(title: title) {
      TextField(title, text: text, axis: multiline ? .vertical : .horizontal)
        .lineLimit(multiline ? 3...8 : 1...2).focused($focused)
    }
  }
  private func optionalDate(_ title: String, value: Binding<String?>) -> some View {
    textField(
      title,
      text: Binding(
        get: { value.wrappedValue ?? "" },
        set: {
          value.wrappedValue = $0.isEmpty ? nil : $0
        }))
  }
  private func save() async {
    guard !busy else { return }
    busy = true
    error = nil
    focused = false
    defer { busy = false }
    var submitted = false
    do {
      guard
        input.lines.allSatisfy({
          !$0.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !$0.quantity.isEmpty && !$0.unitPrice.isEmpty
        })
      else { throw DocumentFailure.incomplete }
      let encoder = JSONEncoder()
      encoder.outputFormatting = .sortedKeys
      let attempt = try encoder.encode(input)
      if let lastAttempt, attempt != lastAttempt {
        input.operation = UUID().uuidString.lowercased()
      }
      lastAttempt = try encoder.encode(input)
      submitted = true
      saved(try await workspace.save(input, editing: editing))
    } catch is CancellationError {} catch {
      if submitted {
        unknown =
          (error as? DocumentServiceFailure).map { !(400..<500).contains($0.status) } ?? true
      }
      self.error =
        unknown
        ? "The save could not be confirmed."
        : error.localizedDescription
    }
  }
}
private struct DocumentLineFields: View {
  @Binding var line: DocumentLineInput
  let focused: FocusState<Bool>.Binding
  var body: some View {
    VStack(spacing: 16) {
      MargaretField(title: "Item or service") {
        TextField("Description", text: $line.description, axis: .vertical).focused(focused)
      }
      MargaretField(title: "Quantity") {
        TextField("1", text: $line.quantity).keyboardType(.decimalPad).focused(focused)
      }
      MargaretField(title: "Unit price before VAT") {
        TextField("0.00", text: $line.unitPrice).keyboardType(.decimalPad).focused(focused)
      }
      MargaretField(title: "VAT rate · % (blank uses business rate)") {
        TextField(
          "Business rate",
          text: Binding(
            get: {
              line.rateText ?? line.taxBps.map { DocumentDisplay.decimal($0, places: 2) } ?? ""
            }, set: { line.rateText = $0 })
        ).keyboardType(.decimalPad).focused(focused)
      }
      Divider()
    }
  }
}
