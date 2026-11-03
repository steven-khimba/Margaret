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
  var excludeLearning = false
  var attachments: [NoteFile] = []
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
  var version = 4
  var enquiry = EnquiryDraft()
  var notes: [String: String] = [:]
  var noteAttachments: [String: [NoteFile]] = [:]
  var noteContexts: [String: NoteDraftContext] = [:]
  var noteExclusions: [String: Bool] = [:]
  var noteRevisions: [String: UUID] = [:]
  var pendingEnquiry: PendingEnquirySave?
  var pendingNotes: [String: PendingNoteSave] = [:]
  enum CodingKeys: CodingKey {
    case version, enquiry, notes, noteContexts, lastJobID, noteExclusions, noteRevisions
    case pendingEnquiry, pendingNotes, noteAttachments
  }
  init() {}
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    version = try values.decode(Int.self, forKey: .version)
    enquiry = try values.decode(EnquiryDraft.self, forKey: .enquiry)
    notes = try values.decode([String: String].self, forKey: .notes)
    noteContexts =
      try values.decodeIfPresent([String: NoteDraftContext].self, forKey: .noteContexts) ?? [:]
    noteAttachments =
      try values.decodeIfPresent([String: [NoteFile]].self, forKey: .noteAttachments) ?? [:]
    lastJobID = try values.decodeIfPresent(String.self, forKey: .lastJobID)
    noteExclusions = try values.decodeIfPresent([String: Bool].self, forKey: .noteExclusions) ?? [:]
    noteRevisions = try values.decodeIfPresent([String: UUID].self, forKey: .noteRevisions) ?? [:]
    pendingEnquiry = try values.decodeIfPresent(PendingEnquirySave.self, forKey: .pendingEnquiry)
    pendingNotes =
      try values.decodeIfPresent([String: PendingNoteSave].self, forKey: .pendingNotes) ?? [:]
  }
  var lastJobID: String?
}

/// Local drafts are scoped to the signed-in person, business and service.
/// They never authorize a request and are never included in device backups.
@MainActor @Observable final class WorkspaceMemory {
  var enquiry: EnquiryDraft { didSet { persist() } }
  var notes: [String: String] {
    didSet {
      guard !applyingSnapshot else { return }
      for jobID in Set(oldValue.keys).union(notes.keys) where oldValue[jobID] != notes[jobID] {
        noteRevisions[jobID] = UUID()
        if notes[jobID] == nil {
          noteAttachments[jobID] = nil
          noteContexts[jobID] = nil
          noteExclusions[jobID] = nil
        }
      }
      persist()
    }
  }
  private var noteAttachments: [String: [NoteFile]] = [:]
  private var noteContexts: [String: NoteDraftContext] = [:]
  private var noteExclusions: [String: Bool] = [:]
  private(set) var pendingEnquiry: PendingEnquirySave?
  private var pendingNotes: [String: PendingNoteSave] = [:]
  func pendingNote(jobID: String) -> PendingNoteSave? { pendingNotes[jobID] }
  func noteExclusion(jobID: String) -> Bool { noteExclusions[jobID] ?? false }
  func setNoteExclusion(jobID: String, excluded: Bool) {
    guard noteExclusion(jobID: jobID) != excluded else { return }
    noteExclusions[jobID] = excluded
    noteRevisions[jobID] = UUID()
    persist()
  }
  func noteContext(jobID: String) -> NoteDraftContext? { noteContexts[jobID] }
  func updateNote(job: Job, text: String) {
    if (notes[job.id] == nil || notes[job.id]?.isEmpty == true)
      && attachments(jobID: job.id).isEmpty {
      if let customerId = job.customerID, let version = job.contextVersion {
        noteContexts[job.id] = NoteDraftContext(customerId: customerId, contextVersion: version)
      }
    }
    notes[job.id] = text
  }
  func restoreNote(jobID: String, draft: SavedNoteDraft) {
    noteContexts[jobID] = draft.context
    noteExclusions[jobID] = draft.excludeLearning
    noteAttachments[jobID] = draft.attachments
    notes[jobID] = draft.text
  }
  var attachmentDirectory: URL {
    fileURL.deletingPathExtension().appendingPathExtension("attachments")
  }
  func pendingAttachments(jobID: String) -> [NoteFile] {
    pendingNotes[jobID]?.input.attachments ?? []
  }
  func attachments(jobID: String) -> [NoteFile] { noteAttachments[jobID] ?? [] }
  func setAttachments(job: Job, files: [NoteFile]) throws {
    guard let customerId = job.customerID, let contextVersion = job.contextVersion else {
      throw NoteDraftError.unbound
    }
    if let context = noteContexts[job.id],
      context.customerId != customerId || context.contextVersion != contextVersion {
      throw NoteFileFailure.changed
    }
    var saved = snapshot()
    saved.notes[job.id] = saved.notes[job.id] ?? ""
    saved.noteContexts[job.id] = NoteDraftContext(
      customerId: customerId, contextVersion: contextVersion)
    saved.noteAttachments[job.id] = files
    saved.noteRevisions[job.id] = UUID()
    try commit(saved)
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
  private var applyingSnapshot = false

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
      guard [1, 2, 3, 4].contains(decoded.version) else { throw PilotError.unsupportedVersion }
      saved = decoded
    } catch CocoaError.fileReadNoSuchFile {
      // A new workspace has no drafts yet.
    } catch {
      canWrite = false
      storageWarning =
        "Your saved drafts couldn’t be opened. They haven’t been changed. Keep this screen open to keep new writing."
    }
    enquiry = saved.enquiry
    noteAttachments = saved.noteAttachments
    noteContexts = saved.noteContexts
    noteExclusions = saved.noteExclusions
    noteRevisions = saved.noteRevisions
    pendingEnquiry = saved.pendingEnquiry
    pendingNotes = saved.pendingNotes
    notes = saved.notes
    lastJobID = saved.lastJobID
    if canWrite {
      let retained = Set(
        saved.noteAttachments.values.flatMap { $0.map(\.id) }
          + saved.pendingNotes.values.flatMap { ($0.input.attachments ?? []).map(\.id) })
      pruneAttachmentFiles(retaining: retained)
    }
  }

  private func snapshot() -> WorkspaceDraftSnapshot {
    var saved = WorkspaceDraftSnapshot()
    saved.enquiry = enquiry
    saved.notes = notes
    saved.noteAttachments = noteAttachments
    saved.noteContexts = noteContexts
    saved.noteExclusions = noteExclusions
    saved.noteRevisions = noteRevisions
    saved.pendingEnquiry = pendingEnquiry
    saved.pendingNotes = pendingNotes
    saved.lastJobID = lastJobID
    return saved
  }

  private func persist() {
    guard !applyingSnapshot, canWrite else { return }
    do { try write(snapshot()) } catch { reportStorageFailure() }
  }

  private func reportStorageFailure() {
    storageWarning =
      "Your draft is here, but couldn’t be saved on this device. Keep Margaret open for now."
  }

  private func write(_ snapshot: WorkspaceDraftSnapshot) throws {
    guard canWrite else { throw SessionError.storage }
    var directory = fileURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    try JSONEncoder().encode(snapshot).write(
      to: fileURL, options: [.atomic, .completeFileProtection])
    storageWarning = nil
  }

  // Commit pending requests and draft completion in the same protected file.
  private func commit(_ saved: WorkspaceDraftSnapshot) throws {
    do {
      try write(saved)
    } catch {
      reportStorageFailure()
      throw error
    }
    applyingSnapshot = true
    defer { applyingSnapshot = false }
    enquiry = saved.enquiry
    notes = saved.notes
    noteAttachments = saved.noteAttachments
    noteContexts = saved.noteContexts
    noteExclusions = saved.noteExclusions
    noteRevisions = saved.noteRevisions
    pendingEnquiry = saved.pendingEnquiry
    pendingNotes = saved.pendingNotes
    lastJobID = saved.lastJobID
  }

  func beginEnquiry(_ draft: EnquiryDraft, operation: String) throws -> PendingEnquirySave {
    if let pendingEnquiry { return pendingEnquiry }
    var saved = snapshot()
    let pending = PendingEnquirySave(operation: operation, draft: draft)
    saved.pendingEnquiry = pending
    try commit(saved)
    return pending
  }
  func finishEnquiry(_ pending: PendingEnquirySave, jobID: String) throws {
    guard pendingEnquiry?.operation == pending.operation else { throw SessionError.request }
    var saved = snapshot()
    if saved.enquiry == pending.draft { saved.enquiry = EnquiryDraft() }
    saved.pendingEnquiry = nil
    saved.lastJobID = jobID
    try commit(saved)
  }
  func rejectEnquiry() throws {
    var saved = snapshot()
    saved.pendingEnquiry = nil
    try commit(saved)
  }
  func beginNote(jobID: String, input: NoteSubmission, operation: String) throws -> PendingNoteSave {
    var saved = snapshot()
    if let pending = saved.pendingNotes[jobID] {
      // An explicit retry can confirm a cleared/undone draft with identical content.
      // Edits made after this attempt begins still get a different revision.
      guard pending.input == input, saved.notes[jobID] == input.text,
        (saved.noteAttachments[jobID] ?? []) == (input.attachments ?? [])
      else { return pending }
      let confirmed = PendingNoteSave(
        operation: pending.operation, input: pending.input,
        revision: saved.noteRevisions[jobID] ?? UUID())
      saved.noteRevisions[jobID] = confirmed.revision
      saved.pendingNotes[jobID] = confirmed
      try commit(saved)
      return confirmed
    }
    let revision = saved.noteRevisions[jobID] ?? UUID()
    saved.noteRevisions[jobID] = revision
    let pending = PendingNoteSave(operation: operation, input: input, revision: revision)
    saved.pendingNotes[jobID] = pending
    try commit(saved)
    return pending
  }
  func finishNote(jobID: String, pending: PendingNoteSave) throws {
    guard pendingNotes[jobID]?.operation == pending.operation else { throw SessionError.request }
    var saved = snapshot()
    if saved.noteRevisions[jobID] == pending.revision {
      saved.notes[jobID] = nil
      saved.noteAttachments[jobID] = nil
      saved.noteContexts[jobID] = nil
      saved.noteExclusions[jobID] = nil
      saved.noteRevisions[jobID] = nil
    }
    saved.pendingNotes[jobID] = nil
    try commit(saved)
  }
  func rejectNote(jobID: String) throws {
    var saved = snapshot()
    saved.pendingNotes[jobID] = nil
    try commit(saved)
  }
}
