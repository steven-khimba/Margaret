import Foundation

@MainActor extension WorkspaceMemory {
  func attachmentData(_ file: NoteFile) throws -> Data {
    guard file.valid else { throw NoteFileFailure.invalid }
    let handle = try FileHandle(forReadingFrom: attachmentDirectory.appending(path: file.id))
    defer { try? handle.close() }
    let data = try handle.read(upToCount: NoteFile.limit + 1) ?? Data()
    guard data.count == file.byteCount, NoteFile.fingerprint(data) == file.hash else {
      throw NoteFileFailure.invalid
    }
    return data
  }
  func addAttachment(job: Job, name: String, contentType: String, data: Data) throws {
    let files = attachments(jobID: job.id)
    guard !data.isEmpty, data.count <= NoteFile.limit else { throw NoteFileFailure.limit }
    if let context = noteContext(jobID: job.id),
      context.customerId != job.customerID || context.contextVersion != job.contextVersion {
      throw NoteFileFailure.changed
    }
    let file = NoteFile(
      id: UUID().uuidString.lowercased(), name: name,
      contentType: contentType, byteCount: data.count, hash: NoteFile.fingerprint(data))
    guard file.valid else { throw NoteFileFailure.invalid }
    var directory = attachmentDirectory
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    for original in files + pendingAttachments(jobID: job.id)
      where original.hash == file.hash && original.byteCount == data.count {
      guard original.valid else { throw NoteFileFailure.invalid }
      try data.write(
        to: directory.appending(path: original.id), options: [.atomic, .completeFileProtection])
    }
    if files.contains(where: {
      $0.hash == file.hash && $0.name == file.name && $0.contentType == file.contentType
    }) { return }
    guard files.count < 5, files.reduce(data.count, { $0 + $1.byteCount }) <= NoteFile.limit
    else { throw NoteFileFailure.limit }
    try data.write(
      to: directory.appending(path: file.id), options: [.atomic, .completeFileProtection])
    try setAttachments(job: job, files: files + [file])
  }
  func previewAttachment(_ file: NoteFile) throws -> URL {
    try previewFile(file, data: attachmentData(file))
  }
  func previewFile(_ file: NoteFile, data: Data) throws -> URL {
    guard file.valid, data.count == file.byteCount, NoteFile.fingerprint(data) == file.hash else {
      throw NoteFileFailure.invalid
    }
    var directory = URL.cachesDirectory.appending(path: "NoteFilePreviews").appending(
      path: attachmentDirectory.lastPathComponent
    ).appending(path: file.id)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    let url = directory.appending(path: file.name)
    try data.write(to: url, options: [.atomic, .completeFileProtection])
    return url
  }
  func pruneAttachmentFiles(retaining: Set<String>) {
    guard let files = try? FileManager.default.contentsOfDirectory(
      at: attachmentDirectory, includingPropertiesForKeys: nil) else { return }
    for file in files
      where UUID(uuidString: file.lastPathComponent) != nil
        && !retaining.contains(file.lastPathComponent) {
      try? FileManager.default.removeItem(at: file)
    }
  }
}
