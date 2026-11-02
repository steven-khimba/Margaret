import CryptoKit
import Foundation
import Observation

struct EnquiryDraft: Codable, Equatable {
  var customer = ""
  var title = ""
  var site = ""
  var scheduledAt: String?
  var durationMinutes: Int?
  var customerId: String?
  var isEmpty: Bool {
    customer.isEmpty && title.isEmpty && site.isEmpty && scheduledAt == nil && customerId == nil
  }
}

struct NoteDraftContext: Codable, Equatable {
  let customerId: String
  let contextVersion: Int
}
struct SavedNoteDraft {
  let text: String
  let context: NoteDraftContext?
}
enum NoteDraftError: LocalizedError {
  case unbound, customerChanged
  var errorDescription: String? {
    switch self {
    case .unbound:
      "This saved draft has no customer reference. Copy any text you need, clear the draft and start a new note."
    case .customerChanged:
      "This draft belongs to an earlier customer context. "
        + "Copy any text you need and clear it before writing for this customer."
    }
  }
}

private struct WorkspaceDraftSnapshot: Codable {
  var version = 2
  var enquiry = EnquiryDraft()
  var notes: [String: String] = [:]
  var noteContexts: [String: NoteDraftContext] = [:]
  enum CodingKeys: CodingKey { case version, enquiry, notes, noteContexts, lastJobID }
  init() {}
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    version = try values.decode(Int.self, forKey: .version)
    enquiry = try values.decode(EnquiryDraft.self, forKey: .enquiry)
    notes = try values.decode([String: String].self, forKey: .notes)
    noteContexts =
      try values.decodeIfPresent([String: NoteDraftContext].self, forKey: .noteContexts) ?? [:]
    lastJobID = try values.decodeIfPresent(String.self, forKey: .lastJobID)
  }
  var lastJobID: String?
}

/// Local drafts are scoped to the signed-in person, business and service.
/// They never authorize a request and are never included in device backups.
@MainActor @Observable final class WorkspaceMemory {
  var enquiry: EnquiryDraft { didSet { persist() } }
  var notes: [String: String] {
    didSet {
      for jobID in Set(oldValue.keys).union(notes.keys) where oldValue[jobID] != notes[jobID] {
        noteRevisions[jobID] = UUID()
        if notes[jobID] == nil { noteContexts[jobID] = nil }
      }
      persist()
    }
  }
  private var noteContexts: [String: NoteDraftContext] = [:]
  func noteContext(jobID: String) -> NoteDraftContext? { noteContexts[jobID] }
  func updateNote(job: Job, text: String) {
    if notes[job.id] == nil || notes[job.id]?.isEmpty == true {
      if let customerId = job.customerID, let version = job.contextVersion {
        noteContexts[job.id] = NoteDraftContext(customerId: customerId, contextVersion: version)
      }
    }
    notes[job.id] = text
  }
  func restoreNote(jobID: String, draft: SavedNoteDraft) {
    noteContexts[jobID] = draft.context
    notes[jobID] = draft.text
  }
  private var noteRevisions: [String: UUID] = [:]
  func noteRevision(jobID: String) -> UUID? { noteRevisions[jobID] }
  func clearSavedNote(jobID: String, revision: UUID?) {
    guard noteRevisions[jobID] == revision else { return }
    notes[jobID] = nil
  }
  var lastJobID: String? { didSet { persist() } }
  private(set) var storageWarning: String?
  private let fileURL: URL
  private var canWrite = true

  static func location(
    service: String, user: String, business: String,
    directory: URL = .applicationSupportDirectory
  ) -> URL {
    // Length prefixes prevent ambiguous scopes when identifiers contain separators.
    let scope = [service, user, business].map { "\($0.utf8.count):\($0)" }.joined()
    let digest = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
    return directory.appending(path: "WorkspaceDrafts").appending(path: digest + ".json")
  }

  init(fileURL: URL) {
    self.fileURL = fileURL
    var saved = WorkspaceDraftSnapshot()
    do {
      let decoded = try JSONDecoder().decode(
        WorkspaceDraftSnapshot.self, from: Data(contentsOf: fileURL))
      guard [1, 2].contains(decoded.version) else { throw PilotError.unsupportedVersion }
      saved = decoded
    } catch CocoaError.fileReadNoSuchFile {
      // A new workspace has no drafts yet.
    } catch {
      canWrite = false
      storageWarning =
        "Your saved drafts couldn’t be opened. They haven’t been changed. Keep this screen open to keep new writing."
    }
    enquiry = saved.enquiry
    noteContexts = saved.noteContexts
    notes = saved.notes
    lastJobID = saved.lastJobID
  }

  private func persist() {
    guard canWrite else { return }
    do {
      var directory = fileURL.deletingLastPathComponent()
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try directory.setResourceValues(values)
      var snapshot = WorkspaceDraftSnapshot()
      snapshot.enquiry = enquiry
      snapshot.notes = notes
      snapshot.noteContexts = noteContexts
      snapshot.lastJobID = lastJobID
      try JSONEncoder().encode(snapshot).write(
        to: fileURL, options: [.atomic, .completeFileProtection])
      storageWarning = nil
    } catch {
      storageWarning =
        "Your draft is here, but couldn’t be saved on this device. Keep Margaret open for now."
    }
  }
}
