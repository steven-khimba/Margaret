import CryptoKit
import Foundation

struct NoteFile: Codable, Equatable, Identifiable, Sendable {
  let id: String
  let name: String
  let contentType: String
  let byteCount: Int
  let hash: String
  static let limit = 5 * 1024 * 1024
  var valid: Bool {
    UUID(uuidString: id) != nil && !name.isEmpty && name.count <= 160
      && ![".", ".."].contains(name)
      && name.unicodeScalars.allSatisfy {
        $0.value >= 32 && $0.value != 127 && $0 != "/" && $0 != "\\"
      }
      && byteCount > 0 && byteCount <= Self.limit
      && hash.count == 64 && hash.allSatisfy { "0123456789abcdef".contains($0) }
  }
  static func validateSaved(_ note: SiteNote, input: NoteSubmission) throws {
    let expected = input.attachments ?? []
    let saved = note.attachments ?? []
    guard saved.count == expected.count, Set(saved.map(\.id)).count == saved.count,
      note.body == input.text.trimmingCharacters(in: .whitespacesAndNewlines)
    else { throw NoteFileFailure.invalid }
    for (result, original) in zip(saved, expected) {
      guard result.valid, result.hash == original.hash, result.byteCount == original.byteCount,
        result.name == original.name.trimmingCharacters(in: .whitespacesAndNewlines),
        result.contentType == original.contentType
      else { throw NoteFileFailure.invalid }
    }
  }
  static func fingerprint(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
struct LoadedNoteFile: Sendable {
  let name: String
  let contentType: String
  let data: Data
}
struct NoteFileUpload: Encodable {
  let id: String
  let name: String
  let contentType: String
  let byteCount: Int
  let dataBase64: Data
}
struct NoteWireSubmission: Encodable {
  let text: String
  let excludeLearning: Bool
  let customerId: String
  let contextVersion: Int
  let attachments: [NoteFileUpload]?
  @MainActor init(_ input: NoteSubmission, memory: WorkspaceMemory) throws {
    text = input.text
    excludeLearning = input.excludeLearning
    customerId = input.customerId
    contextVersion = input.contextVersion
    attachments = try input.attachments.map { files in
      try files.map { file in
        NoteFileUpload(
          id: file.id, name: file.name, contentType: file.contentType,
          byteCount: file.byteCount, dataBase64: try memory.attachmentData(file))
      }
    }
  }
}
enum NoteFileFailure: LocalizedError {
  case limit, unavailable, invalid, changed
  var errorDescription: String? {
    switch self {
    case .limit: "Choose up to five photos or files, totalling at most 5 MB."
    case .unavailable: "This attachment couldn’t be opened. Choose it again."
    case .invalid: "This attachment couldn’t be verified. Choose it again."
    case .changed: "This draft belongs to another customer. Reopen the job before adding files."
    }
  }
}
