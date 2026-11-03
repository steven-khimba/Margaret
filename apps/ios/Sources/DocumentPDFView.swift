import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct DocumentPDFView: View {
  let data: Data
  var filename = "Margaret-document"
  var closed: (() -> Void)?
  var actions: [MargaretHeaderAction] = []
  @State private var exporting = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "PDF preview", close: { if let closed { closed() } else { dismiss() } }, actions: actions)
      NativeDocumentPDF(data: data)
        .accessibilityIdentifier("document-pdf-view")
      if let error { MargaretFeedback(text: error).padding(MargaretTheme.margin) }
      MargaretBottomAction {
        Button("Export PDF", systemImage: "square.and.arrow.up") { exporting = true }
      }
    }
    .background(MargaretTheme.ground)
    .fileExporter(
      isPresented: $exporting, document: FixedPDF(data: data), contentType: .pdf,
      defaultFilename: filename
    ) { result in
      if case .failure(let failure) = result { error = failure.localizedDescription }
    }
  }
}
private struct NativeDocumentPDF: UIViewRepresentable {
  let data: Data
  func makeCoordinator() -> Coordinator { Coordinator(data: data) }
  func makeUIView(context: Context) -> PDFView {
    let view = PDFView()
    view.autoScales = true
    view.displayMode = .singlePageContinuous
    view.document = PDFDocument(data: data)
    return view
  }
  func updateUIView(_ view: PDFView, context: Context) {
    if context.coordinator.data != data {
      context.coordinator.data = data
      view.document = PDFDocument(data: data)
    }
  }
  final class Coordinator {
    var data: Data
    init(data: Data) { self.data = data }
  }
}
private struct FixedPDF: FileDocument {
  static var readableContentTypes: [UTType] { [.pdf] }
  let data: Data
  init(data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws {
    guard let bytes = configuration.file.regularFileContents else {
      throw DocumentFailure.invalidPDF
    }
    data = bytes
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}
struct DocumentPDFItem: Identifiable {
  let id = UUID()
  let data: Data
  var filename = "Margaret-preview"
}
