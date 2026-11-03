import QuickLook
import SwiftUI

struct DocumentSupportingFiles: View {
  let api: DocumentAPI
  let document: CommercialDocument
  @State private var busy = false
  @State private var preview: URL?
  @State private var error: String?
  var body: some View {
    if let files = document.snapshot.attachments, !files.isEmpty {
      MargaretSection(title: "Supporting files") {
        ForEach(files) { file in
          Button(file.name, systemImage: "paperclip") {
            Task { await open(file) }
          }.buttonStyle(MargaretButtonStyle(primary: false, compact: true)).disabled(busy)
        }
        if busy { ProgressView("Opening file…") }
        if let error { MargaretFeedback(text: error) }
      }.quickLookPreview($preview)
    }
  }
  private func open(_ attachment: CommercialAttachment) async {
    busy = true
    error = nil
    defer { busy = false }
    do {
      guard attachment.noteFile.valid else { throw NoteFileFailure.invalid }
      let data = try await api.raw("api/documents/\(document.id)/attachments/\(attachment.fileId)",
        "GET", nil, "application/octet-stream", [])
      preview = try CallFileLoader.preview(attachment.noteFile, data: data)
    } catch { self.error = error.localizedDescription }
  }
}
