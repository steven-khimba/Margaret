import QuickLook
import SwiftUI

struct NoteFileList: View {
  let api: DocumentAPI
  let memory: WorkspaceMemory
  let jobID: String
  let noteID: String
  let files: [NoteFile]
  @State private var busy: String?
  @State private var error: String?
  @State private var preview: URL?
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(files) { file in
        Button {
          Task { await open(file) }
        } label: {
          HStack(spacing: 12) {
            Label(
              file.name, systemImage: file.contentType.hasPrefix("image/") ? "photo" : "paperclip"
            )
            .multilineTextAlignment(.leading)
            if busy == file.id { ProgressView().tint(MargaretTheme.ink) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(MargaretButtonStyle(primary: false, compact: true))
        .disabled(busy != nil)
      }
      if let error { MargaretFeedback(text: error) }
    }
    .quickLookPreview($preview)
  }
  private func open(_ file: NoteFile) async {
    guard file.valid else {
      error = NoteFileFailure.invalid.localizedDescription
      return
    }
    busy = file.id
    error = nil
    defer { busy = nil }
    do {
      let data = try await api.raw(
        "api/jobs/" + jobID + "/notes/" + noteID + "/files/" + file.id,
        "GET", nil, "application/octet-stream", [])
      try Task.checkCancellation()
      preview = try memory.previewFile(file, data: data)
    } catch is CancellationError {} catch { self.error = error.localizedDescription }
  }
}
