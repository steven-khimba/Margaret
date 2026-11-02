import XCTest

@testable import Margaret

@MainActor final class WorkspaceMemoryTests: XCTestCase {
  private func directory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  }

  func testNoteOptionsSurviveRestartAndClearUndo() {
    let file = directory().appending(path: "draft.json")
    let memory = WorkspaceMemory(fileURL: file)
    memory.notes["job"] = "Private writing"
    memory.setNoteExclusion(jobID: "job", excluded: true)
    let restored = WorkspaceMemory(fileURL: file)
    XCTAssertTrue(restored.noteExclusion(jobID: "job"))
    let undo = SavedNoteDraft(text: "Private writing", context: nil, excludeLearning: true)
    restored.notes["job"] = nil
    XCTAssertFalse(restored.noteExclusion(jobID: "job"))
    restored.restoreNote(jobID: "job", draft: undo)
    XCTAssertTrue(WorkspaceMemory(fileURL: file).noteExclusion(jobID: "job"))
  }

  func testCompletionWriteFailureRetainsDraftAndPendingOperation() throws {
    let file = directory().appending(path: "draft.json")
    let memory = WorkspaceMemory(fileURL: file)
    let draft = EnquiryDraft(customer: "Customer", title: "Work", site: "")
    memory.enquiry = draft
    let pending = try memory.beginEnquiry(draft, operation: "operation")
    let backup = file.appendingPathExtension("backup")
    try FileManager.default.moveItem(at: file, to: backup)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    XCTAssertThrowsError(try memory.finishEnquiry(pending, jobID: "saved"))
    XCTAssertEqual(memory.enquiry, draft)
    XCTAssertEqual(memory.pendingEnquiry?.operation, "operation")
    XCTAssertNotNil(memory.storageWarning)
    try FileManager.default.removeItem(at: file)
    try FileManager.default.moveItem(at: backup, to: file)
    let restored = WorkspaceMemory(fileURL: file)
    XCTAssertEqual(restored.pendingEnquiry?.operation, "operation")
    try restored.finishEnquiry(pending, jobID: "saved")
    let completed = WorkspaceMemory(fileURL: file)
    XCTAssertTrue(completed.enquiry.isEmpty)
    XCTAssertNil(completed.pendingEnquiry)
    XCTAssertEqual(completed.lastJobID, "saved")
  }

  func testPendingSaveKeysBindContentPathAndWorkspaceWithoutStoringCustomerText() throws {
    let file = directory().appending(path: "save-keys.json")
    let keys = try SaveRetryKeys(fileURL: file)
    let body = Data("Private customer details".utf8)
    let key = try keys.key(path: "api/jobs", body: body)
    let changed = try keys.key(path: "api/jobs", body: Data("Changed details".utf8))
    XCTAssertNotEqual(changed, key)
    XCTAssertNotEqual(try keys.key(path: "api/jobs/job/notes", body: body), key)
    XCTAssertEqual(try SaveRetryKeys(fileURL: file).key(path: "api/jobs", body: body), key)
    XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("Private customer"))
    let other = try SaveRetryKeys(fileURL: directory().appending(path: "save-keys.json"))
    XCTAssertNotEqual(try other.key(path: "api/jobs", body: body), key)
    try keys.confirmed(key)
    XCTAssertNotEqual(try SaveRetryKeys(fileURL: file).key(path: "api/jobs", body: body), key)
    XCTAssertEqual(
      try SaveRetryKeys(fileURL: file).key(path: "api/jobs", body: Data("Changed details".utf8)),
      changed)
  }

  func testDraftsAndRecentJobSurviveRestartWithinTheirWorkspace() throws {
    let root = directory()
    let file = WorkspaceMemory.location(
      service: "https://test.example", user: "alice", business: "one", directory: root)
    let memory = WorkspaceMemory(fileURL: file)
    memory.enquiry = EnquiryDraft(customer: "Test customer", title: "Paint hall", site: "")
    memory.notes["job-one"] = "Check the finish"
    memory.lastJobID = "job-one"
    XCTAssertNil(memory.storageWarning)
    let restored = WorkspaceMemory(fileURL: file)
    XCTAssertEqual(restored.enquiry, memory.enquiry)
    XCTAssertEqual(restored.notes["job-one"], "Check the finish")
    XCTAssertEqual(restored.lastJobID, "job-one")
    for (service, user, business) in [
      ("https://test.example", "bob", "one"),
      ("https://test.example", "alice", "two"),
      ("https://other.example", "alice", "one")
    ] {
      let other = WorkspaceMemory(
        fileURL: WorkspaceMemory.location(
          service: service, user: user, business: business, directory: root))
      XCTAssertTrue(other.enquiry.isEmpty)
      XCTAssertTrue(other.notes.isEmpty)
      XCTAssertNil(other.lastJobID)
    }
    let resources = try file.deletingLastPathComponent().resourceValues(forKeys: [
      .isExcludedFromBackupKey
    ])
    XCTAssertEqual(resources.isExcludedFromBackup, true)
  }

  func testClearedDraftDoesNotReturnAfterRestart() {
    let file = directory().appending(path: "draft.json")
    let memory = WorkspaceMemory(fileURL: file)
    memory.notes["one"] = "Already saved to the server"
    memory.notes["one"] = nil
    memory.enquiry = EnquiryDraft(customer: "Customer", title: "Job", site: "")
    memory.enquiry = EnquiryDraft()
    let restored = WorkspaceMemory(fileURL: file)
    XCTAssertTrue(restored.notes.isEmpty)
    XCTAssertTrue(restored.enquiry.isEmpty)
  }

  func testExistingCustomerBindingSurvivesDraftRestartAndClearing() throws {
    let file = directory().appending(path: "draft.json")
    let memory = WorkspaceMemory(fileURL: file)
    memory.enquiry = EnquiryDraft(
      customer: "Same name", title: "Paint hall", site: "North site", customerId: "customer-a")
    let restored = WorkspaceMemory(fileURL: file)
    XCTAssertEqual(restored.enquiry.customerId, "customer-a")
    XCTAssertEqual(restored.enquiry.customer, "Same name")
    XCTAssertEqual(restored.enquiry.site, "North site")
    restored.enquiry.customerId = nil
    XCTAssertNil(WorkspaceMemory(fileURL: file).enquiry.customerId)
    restored.enquiry = EnquiryDraft(customerId: "customer-b")
    XCTAssertFalse(restored.enquiry.isEmpty)
    restored.enquiry = EnquiryDraft()
    XCTAssertTrue(WorkspaceMemory(fileURL: file).enquiry.isEmpty)
  }

  func testLegacyEnquiryDraftDoesNotInferCustomerIdentityFromItsName() throws {
    let file = directory().appending(path: "draft.json")
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let legacy = """
      {"version":2,"enquiry":{"customer":"Same name","title":"Paint hall","site":"North site"},"notes":{}}
      """
    try Data(legacy.utf8).write(to: file)
    let restored = WorkspaceMemory(fileURL: file)
    XCTAssertNil(restored.storageWarning)
    XCTAssertEqual(restored.enquiry.customer, "Same name")
    XCTAssertNil(restored.enquiry.customerId)
    restored.enquiry.title = "Updated title"
    XCTAssertEqual(WorkspaceMemory(fileURL: file).enquiry.title, "Updated title")
  }

  func testLateSavePreservesChangedDraftEvenWhenTextReturnsToOriginal() {
    let file = directory().appending(path: "draft.json")
    let memory = WorkspaceMemory(fileURL: file)
    memory.notes["one"] = "Original"
    let submitted = memory.noteRevision(jobID: "one")
    memory.notes["one"] = "New writing"
    memory.clearSavedNote(jobID: "one", revision: submitted)
    XCTAssertEqual(WorkspaceMemory(fileURL: file).notes["one"], "New writing")
    memory.notes["one"] = "Original"
    memory.clearSavedNote(jobID: "one", revision: submitted)
    XCTAssertEqual(memory.notes["one"], "Original")
    let current = memory.noteRevision(jobID: "one")
    memory.notes["two"] = "A different job"
    memory.clearSavedNote(jobID: "one", revision: current)
    XCTAssertNil(WorkspaceMemory(fileURL: file).notes["one"])
    XCTAssertEqual(memory.notes["two"], "A different job")
  }

  func testUnreadableDraftIsPreservedAndWarnsBeforeWriting() throws {
    let root = directory()
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let file = root.appending(path: "draft.json")
    let original = Data("unreadable saved draft".utf8)
    try original.write(to: file)
    let memory = WorkspaceMemory(fileURL: file)
    XCTAssertNotNil(memory.storageWarning)
    memory.notes["one"] = "New writing remains available in memory"
    XCTAssertEqual(try Data(contentsOf: file), original)
    XCTAssertEqual(memory.notes["one"], "New writing remains available in memory")
  }

  func testStorageFailureKeepsCurrentDraftAndReportsIt() throws {
    let root = directory()
    try Data("a file cannot hold a child".utf8).write(to: root)
    let memory = WorkspaceMemory(fileURL: root.appending(path: "draft.json"))
    memory.enquiry.title = "Unfinished job"
    XCTAssertEqual(memory.enquiry.title, "Unfinished job")
    XCTAssertNotNil(memory.storageWarning)
  }
}
