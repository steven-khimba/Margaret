import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct NoteAttachmentPicker: View {
  let memory: WorkspaceMemory
  let job: Job
  var disabled = false
  @State private var photo: PhotosPickerItem?
  @State private var camera = false
  @State private var importer = false
  @Binding var busy: Bool
  @State private var error: String?
  @State private var preview: URL?
  @State private var task: Task<Void, Never>?
  private var files: [NoteFile] { memory.attachments(jobID: job.id) }

  var body: some View {
    MargaretSection(title: "Photos and files") {
      ForEach(files) { file in
        HStack(spacing: 16) {
          Button {
            do { preview = try memory.previewAttachment(file) } catch {
              self.error = error.localizedDescription
            }
          } label: {
            Label(file.name, systemImage: file.contentType.hasPrefix("image/") ? "photo" : "doc")
              .multilineTextAlignment(.leading)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .buttonStyle(MargaretButtonStyle(primary: false, compact: true))
          Button {
            do {
              try memory.setAttachments(job: job, files: files.filter { $0.id != file.id })
            } catch { self.error = error.localizedDescription }
          } label: {
            Image(systemName: "xmark").frame(width: 44, height: 44)
          }
          .buttonStyle(.plain).accessibilityLabel("Remove " + file.name)
        }
      }
      VStack(spacing: 12) {
        Button("Take a photo", systemImage: "camera") { camera = true }
          .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
          .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
        PhotosPicker(selection: $photo, matching: .images) {
          Label("Choose photos", systemImage: "photo.on.rectangle")
        }
        .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
        Button("Attach files", systemImage: "paperclip") { importer = true }
          .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      }
      .disabled(files.count >= 5)
      Text("Up to five photos or files, 5 MB in total. Photos are resized.")
        .font(.callout).foregroundStyle(MargaretTheme.muted)
      if busy { ProgressView("Adding attachment…").tint(MargaretTheme.ink) }
      if let error { MargaretFeedback(text: error) }
    }
    .disabled(disabled || busy)
    .quickLookPreview($preview)
    .onChange(of: photo) { _, selected in
      guard let selected else { return }
      task = Task {
        await receive {
          guard let data = try await selected.loadTransferable(type: Data.self) else {
            throw NoteFileFailure.unavailable
          }
          return LoadedNoteFile(
            name: "Photo-" + UUID().uuidString.prefix(8) + ".jpg", contentType: "image/jpeg",
            data: try DocumentImage.jpeg(DocumentImage.thumbnail(data)))
        }
        photo = nil
      }
    }
    .fileImporter(
      isPresented: $importer, allowedContentTypes: [.item], allowsMultipleSelection: true
    ) { result in
      task = Task {
        do {
          for url in try result.get() { await receive { try await Self.readFile(url) } }
        } catch { self.error = error.localizedDescription }
      }
    }
    .margaretSheet(isPresented: $camera) {
      DocumentCamera { image in
        camera = false
        guard let image else { return }
        task = Task {
          await receive {
            LoadedNoteFile(
              name: "Photo-" + UUID().uuidString.prefix(8) + ".jpg", contentType: "image/jpeg",
              data: try DocumentImage.jpeg(image))
          }
        }
      }.ignoresSafeArea()
    }
    .onDisappear { task?.cancel() }
  }
  private func receive(_ load: () async throws -> LoadedNoteFile) async {
    busy = true
    error = nil
    defer { busy = false }
    do {
      let file = try await load()
      try Task.checkCancellation()
      try memory.addAttachment(
        job: job, name: file.name, contentType: file.contentType, data: file.data)
    } catch is CancellationError {} catch { self.error = error.localizedDescription }
  }
  nonisolated private static func readFile(_ url: URL) async throws -> LoadedNoteFile {
    try await Task.detached {
      let accessed = url.startAccessingSecurityScopedResource()
      defer { if accessed { url.stopAccessingSecurityScopedResource() } }
      let handle = try FileHandle(forReadingFrom: url)
      defer { try? handle.close() }
      let data = try handle.read(upToCount: NoteFile.limit + 1) ?? Data()
      guard !data.isEmpty, data.count <= NoteFile.limit else { throw NoteFileFailure.limit }
      let type = try url.resourceValues(forKeys: [.contentTypeKey]).contentType?.preferredMIMEType
      return LoadedNoteFile(
        name: url.lastPathComponent, contentType: type ?? "application/octet-stream", data: data)
    }.value
  }
}
