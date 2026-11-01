import CryptoKit
import Foundation
import Observation

struct EnquiryDraft: Codable, Equatable {
  var customer = ""
  var title = ""
  var site = ""
  var isEmpty: Bool { customer.isEmpty && title.isEmpty && site.isEmpty }
}

/// Local drafts are scoped to the signed-in person, business and service.
/// They never authorize a request and are never included in device backups.
@MainActor @Observable final class WorkspaceMemory {
  private struct Snapshot: Codable {
    var version = 1
    var enquiry = EnquiryDraft()
    var notes: [String: String] = [:]
    var lastJobID: String?
  }
  var enquiry: EnquiryDraft { didSet { persist() } }
  var notes: [String: String] {
    didSet {
      for jobID in Set(oldValue.keys).union(notes.keys) where oldValue[jobID] != notes[jobID] {
        noteRevisions[jobID] = UUID()
      }
      persist()
    }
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
    var saved = Snapshot()
    do {
      let decoded = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: fileURL))
      guard decoded.version == 1 else { throw PilotError.unsupportedVersion }
      saved = decoded
    } catch CocoaError.fileReadNoSuchFile {
      // A new workspace has no drafts yet.
    } catch {
      canWrite = false
      storageWarning =
        "Your saved drafts couldn’t be opened. They haven’t been changed. Keep this screen open to keep new writing."
    }
    enquiry = saved.enquiry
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
      let snapshot = Snapshot(enquiry: enquiry, notes: notes, lastJobID: lastJobID)
      try JSONEncoder().encode(snapshot).write(
        to: fileURL, options: [.atomic, .completeFileProtection])
      storageWarning = nil
    } catch {
      storageWarning =
        "Your draft is here, but couldn’t be saved on this device. Keep Margaret open for now."
    }
  }
}
