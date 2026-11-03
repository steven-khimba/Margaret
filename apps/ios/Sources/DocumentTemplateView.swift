import SwiftUI

struct DocumentTemplateView: View {
  let workspace: DocumentWorkspace
  var documentID: String?
  var proposed: VoiceTemplateChanges?
  var selected: ((DocumentPreference) -> Void)?
  var cancelled: (() -> Void)?
  @State private var spec = DocumentTemplateSpec.standard
  @State private var preference: DocumentPreference?
  @State private var candidate: DocumentTemplate?
  @State private var candidateSpec: DocumentTemplateSpec?
  @State private var operation = UUID().uuidString.lowercased()
  @State private var preview: DocumentPDFItem?
  @State private var busy = false
  @State private var uploading = false
  @State private var error: String?
  @State private var useOriginal = false
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss
  private func close() { if let cancelled { cancelled() } else { dismiss() } }
  private func dismissFocus() { focused = false }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "PDF style", back: close, disabled: busy || uploading)
      MargaretPage(keyboardActive: focused, dismissKeyboard: dismissFocus) {
        if let preference {
          MargaretSection(
            title: preference.template.customized ? "Your customized style" : "Margaret standard"
          ) {
            Text(
              preference.confirmed
                ? "Your saved style is used for new estimates, quotations and invoices."
                : "Your first PDF. Do you like this layout? Preview it, or make it yours below."
            )
            .foregroundStyle(MargaretTheme.muted)
            Text(
              preference.template.version == 0
                ? "Original Margaret template"
                : "Based on Margaret standard · Style version \(preference.template.version)"
            )
            .font(.footnote).foregroundStyle(MargaretTheme.muted)
          }
          controls
          if let logo = spec.logoAssetId {
            DocumentAssetView(api: workspace.api, id: logo)
            Button("Remove logo") { spec.logoAssetId = nil }
              .buttonStyle(MargaretButtonStyle(primary: false))
          }
          DocumentPhotoPicker(title: "Upload your logo") { data, operation in
            uploading = true
            defer { uploading = false }
            let asset = try await workspace.api.upload(
              data, purpose: "logo", context: nil, operation: operation)
            spec.logoAssetId = asset.id
            useOriginal = false
          }
          MargaretField(title: "Footer text") {
            TextField("Optional footer", text: $spec.footer, axis: .vertical).lineLimit(2...6)
              .focused($focused)
          }
          Button("Preview PDF", systemImage: "doc.richtext") { Task { await showPreview() } }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
          Button("Restore Margaret standard") {
            spec = .standard
            useOriginal = true
          }.buttonStyle(MargaretButtonStyle(primary: false))
          if !workspace.versions.isEmpty {
            MargaretSection(title: "Style versions") {
              ForEach(workspace.versions.prefix(5)) { version in
                Text("Version \(version.version) · \(String(version.createdAt.prefix(10)))")
                  .font(.footnote).foregroundStyle(MargaretTheme.muted)
              }
            }
          }
          Text(
            "Using this style creates a new default for this business. Approved PDFs remain unchanged."
          )
          .font(.footnote).foregroundStyle(MargaretTheme.muted)
        } else if error == nil {
          ProgressView("Loading PDF style…")
        }
        if let error { MargaretFeedback(text: error) }
      }.disabled(busy || uploading || !workspace.owner)
      MargaretBottomAction {
        Button {
          Task { await activate() }
        } label: {
          MargaretActionLabel(title: "Use this style", busy: busy)
        }.disabled(busy || uploading || preference == nil || !workspace.owner)
      }
    }
    .tint(MargaretTheme.ink)
    .background(MargaretTheme.ground).toolbar(.hidden, for: .navigationBar)
    .interactiveDismissDisabled(busy || uploading)
    .margaretSheet(item: $preview) { DocumentPDFView(data: $0.data) }
    .task {
      do {
        try await workspace.settings()
        preference = workspace.preference
        spec = workspace.preference?.template.spec ?? .standard
        proposed?.apply(to: &spec)
      } catch { self.error = error.localizedDescription }
    }
  }
  private var controls: some View {
    VStack(spacing: MargaretTheme.gap) {
      choice("Layout", value: $spec.layout, values: ["classic", "letterhead", "compact"])
      choice("Ink colour", value: $spec.accent, values: ["ink", "forest", "blue"])
      choice("Logo position", value: $spec.logoPosition, values: ["left", "center", "right"])
      MargaretField(title: "Logo width") {
        Picker("Logo width", selection: $spec.logoWidth) {
          Text("Small").tag(64)
          Text("Medium").tag(96)
          Text("Large").tag(144)
        }.pickerStyle(.menu)
      }
      choice(
        "Bank details position", value: $spec.bankPosition,
        values: ["after_totals", "footer", "header_right"])
      choice("Work photos", value: $spec.photoLayout, values: ["grid", "full_width"])
    }
  }
  private func choice(_ title: String, value: Binding<String>, values: [String]) -> some View {
    MargaretField(title: title) {
      Picker(title, selection: value) {
        ForEach(values, id: \.self) {
          Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0)
        }
      }.pickerStyle(.menu)
    }
  }
  private func prepare() async throws -> DocumentTemplate {
    guard let preference else { throw DocumentFailure.changed }
    if spec == preference.template.spec { return preference.template }
    if let candidate, candidateSpec == spec { return candidate }
    if candidateSpec != nil && candidateSpec != spec { operation = UUID().uuidString.lowercased() }
    candidateSpec = spec
    let result: DocumentTemplate = try await workspace.api.request(
      "api/document-templates", method: "POST",
      body: TemplateProposal(
        operation: operation, preferenceVersion: preference.version,
        changes: spec, reset: useOriginal && spec == .standard))
    candidate = result
    return result
  }
  private func showPreview() async {
    await perform {
      let template = try await prepare()
      let query = documentID.map { [URLQueryItem(name: "documentId", value: $0)] } ?? []
      let data = try await workspace.api.pdf(
        "api/document-templates/\(template.id)/preview", query: query)
      preview = DocumentPDFItem(data: data)
    }
  }
  private func activate() async {
    await perform {
      guard let preference else { throw DocumentFailure.changed }
      let template = try await prepare()
      let result: DocumentPreference = try await workspace.api.request(
        "api/document-templates/\(template.id)/activate", method: "POST",
        body: TemplateActivation(preferenceVersion: preference.version))
      workspace.preference = result
      selected?(result)
      dismiss()
    }
  }
  private func perform(_ action: () async throws -> Void) async {
    guard !busy else { return }
    busy = true
    error = nil
    focused = false
    defer { busy = false }
    do { try await action() } catch is CancellationError {} catch {
      self.error = error.localizedDescription
    }
  }
}
struct DocumentAssetView: View {
  let api: DocumentAPI
  let id: String
  @State private var image: UIImage?
  var body: some View {
    Group {
      if let image {
        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180)
          .accessibilityLabel("Uploaded image")
      } else {
        Text("Image uploaded").font(.footnote).foregroundStyle(MargaretTheme.muted)
      }
    }
    .task(id: id) {
      if let bytes = try? await api.raw("api/document-assets/\(id)", "GET", nil, "image/jpeg", []) {
        image = UIImage(data: bytes)
      }
    }
  }
}
