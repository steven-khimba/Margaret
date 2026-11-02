import XCTest

@testable import Margaret

@MainActor final class WorkspaceMemoryTests: XCTestCase {
  private func directory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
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
