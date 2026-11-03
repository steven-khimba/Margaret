import CryptoKit
import Foundation

struct PendingEnquirySave: Codable {
  let operation: String
  let draft: EnquiryDraft
}
struct EnquirySubmission: Encodable {
  let customer: String
  let title: String
  let site: String
  let trade = "painting"
  let scheduledAt: String?
  let timeZone = "Europe/Dublin"
  let customerId: String?
  let durationMinutes: Int?
  init(_ draft: EnquiryDraft) {
    customer = draft.customer
    title = draft.title
    site = draft.site
    scheduledAt = draft.scheduledAt
    customerId = draft.customerId
    durationMinutes = draft.scheduledAt == nil ? nil : draft.durationMinutes
  }
}
struct NoteSubmission: Codable, Equatable {
  var attachments: [NoteFile]?
  let text: String
  let excludeLearning: Bool
  let customerId: String
  let contextVersion: Int
}
struct PendingNoteSave: Codable {
  let operation: String
  let input: NoteSubmission
  let revision: UUID
}
struct SaveRequestRejection: LocalizedError {
  let status: Int
  var errorDescription: String? { SessionError.request.localizedDescription }
}
enum DraftSaveError: LocalizedError {
  case multiplePendingNotes
  var errorDescription: String? {
    "More than one earlier save needs checking. Review the saved notes before continuing."
  }
}

/// Legacy request keys; draft-owned submissions adopt these before their first retry.
@MainActor final class SaveRetryKeys {
  private let fileURL: URL
  private var pending: [String: String]

  init(fileURL: URL) throws {
    self.fileURL = fileURL
    do {
      pending = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: fileURL))
    } catch CocoaError.fileReadNoSuchFile {
      pending = [:]
    }
  }

  func key(path: String, body: Data) throws -> String {
    if let key = existingKey(path: path, body: body) { return key }
    let hash = fingerprint(path: path, body: body)
    let key = UUID().uuidString
    var updated = pending
    updated[hash] = key
    try persist(updated)
    pending = updated
    return key
  }

  func existingKey(path: String, body: Data) -> String? {
    pending[fingerprint(path: path, body: body)]
  }

  private func fingerprint(path: String, body: Data) -> String {
    let scope = Data("\(path.utf8.count):\(path)".utf8) + body
    return SHA256.hash(data: scope).map { String(format: "%02x", $0) }.joined()
  }

  func confirmed(_ key: String) throws {
    guard pending.values.contains(key) else { return }
    let updated = pending.filter { $0.value != key }
    try persist(updated)
    pending = updated
  }

  private func persist(_ updated: [String: String]) throws {
    var directory = fileURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    try JSONEncoder().encode(updated).write(
      to: fileURL, options: [.atomic, .completeFileProtection])
  }
}
