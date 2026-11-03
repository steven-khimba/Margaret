import Foundation
import UniformTypeIdentifiers

/// Security-scoped access lasts only for this bounded read; bytes are owned by the call afterwards.
enum CallFileLoader {
  nonisolated static func read(_ url: URL) async throws -> LoadedNoteFile {
    try await Task.detached {
      let accessed = url.startAccessingSecurityScopedResource()
      defer { if accessed { url.stopAccessingSecurityScopedResource() } }
      let handle = try FileHandle(forReadingFrom: url)
      defer { try? handle.close() }
      let data = try handle.read(upToCount: NoteFile.limit + 1) ?? Data()
      guard !data.isEmpty, data.count <= NoteFile.limit else { throw NoteFileFailure.limit }
      let type = try url.resourceValues(forKeys: [.contentTypeKey]).contentType?.preferredMIMEType
      return LoadedNoteFile(name: url.lastPathComponent,
        contentType: type ?? "application/octet-stream", data: data)
    }.value
  }
  @MainActor static func prepare(_ file: LoadedNoteFile) throws -> LoadedNoteFile {
    let name = file.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.utf16.count <= 160 else { throw NoteFileFailure.invalid }
    guard file.contentType.hasPrefix("image/") else {
      return LoadedNoteFile(name: name, contentType: file.contentType, data: file.data)
    }
    return LoadedNoteFile(name: (name as NSString).deletingPathExtension + ".jpg",
      contentType: "image/jpeg", data: try DocumentImage.jpeg(DocumentImage.thumbnail(file.data)))
  }
  static func preview(_ file: NoteFile, data: Data) throws -> URL {
    guard file.valid, data.count == file.byteCount, NoteFile.fingerprint(data) == file.hash else {
      throw NoteFileFailure.invalid
    }
    var folder = URL.cachesDirectory.appending(path: "CallAttachmentPreviews").appending(path: file.id)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
    let url = folder.appending(path: file.name)
    try data.write(to: url, options: [.atomic, .completeFileProtection])
    return url
  }
}
