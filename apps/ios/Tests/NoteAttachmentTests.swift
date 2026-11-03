import XCTest

@testable import Margaret

@MainActor final class NoteAttachmentTests: XCTestCase {
  private func memory() -> WorkspaceMemory {
    WorkspaceMemory(
      fileURL: URL.temporaryDirectory.appending(path: UUID().uuidString).appending(
        path: "draft.json"))
  }
  private func job(customer: String = "a", context: Int = 1) -> Job {
    Job(
      id: "job", title: "Gate measurements", customer: customer, site: "", status: "enquiry",
      customerID: customer, contextVersion: context)
  }
  func testAttachmentOnlyDraftPersistsProtectedBytesAndSmallMetadataAndRetainsContext() throws {
    let store = memory()
    let bytes = Data(repeating: 65, count: 700_000)
    try store.addAttachment(
      job: job(), name: "Survey.pdf", contentType: "application/pdf", data: bytes)
    let file = try XCTUnwrap(store.attachments(jobID: "job").first)
    XCTAssertEqual(try store.attachmentData(file), bytes)
    XCTAssertEqual(
      try store.attachmentDirectory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        .isExcludedFromBackup, true)
    let url = store.attachmentDirectory.deletingPathExtension().appendingPathExtension("json")
    XCTAssertLessThan(try Data(contentsOf: url).count, 2000)
    let restored = WorkspaceMemory(fileURL: url)
    XCTAssertEqual(restored.attachments(jobID: "job"), [file])
    XCTAssertEqual(try restored.attachmentData(file), bytes)
    restored.updateNote(job: job(customer: "b", context: 2), text: "Still A's draft")
    XCTAssertEqual(
      restored.noteContext(jobID: "job"), NoteDraftContext(customerId: "a", contextVersion: 1))
    XCTAssertThrowsError(
      try restored.addAttachment(
        job: job(customer: "b", context: 2), name: "B.txt", contentType: "text/plain",
        data: Data("B".utf8)))
  }
  func testPendingRetryFreezesAttachmentsAcrossRestartAndPreservesNewerFilesAndUndo() throws {
    let store = memory()
    try store.addAttachment(
      job: job(), name: "First.txt", contentType: "text/plain", data: Data("First".utf8))
    let first = store.attachments(jobID: "job")
    let input = NoteSubmission(
      attachments: first, text: "", excludeLearning: false, customerId: "a", contextVersion: 1)
    let pending = try store.beginNote(jobID: "job", input: input, operation: "same-operation")
    try store.addAttachment(
      job: job(), name: "Second.txt", contentType: "text/plain", data: Data("Second".utf8))
    let newer = store.attachments(jobID: "job")
    let restarted = WorkspaceMemory(
      fileURL: store.attachmentDirectory.deletingPathExtension().appendingPathExtension("json"))
    XCTAssertEqual(restarted.pendingNote(jobID: "job")?.input, input)
    let wire = try NoteWireSubmission(input, memory: restarted)
    XCTAssertEqual(wire.attachments?.first?.dataBase64, Data("First".utf8))
    try restarted.finishNote(jobID: "job", pending: pending)
    XCTAssertEqual(restarted.attachments(jobID: "job"), newer)
    let undo = SavedNoteDraft(
      text: "", context: restarted.noteContext(jobID: "job"), attachments: newer)
    restarted.notes["job"] = nil
    XCTAssertTrue(restarted.attachments(jobID: "job").isEmpty)
    restarted.restoreNote(jobID: "job", draft: undo)
    XCTAssertEqual(restarted.attachments(jobID: "job"), newer)
    XCTAssertEqual(try restarted.attachmentData(try XCTUnwrap(newer.last)), Data("Second".utf8))
  }
  func testCorruptBytesAndAnotherWorkspaceCannotSupplyAnAttachment() throws {
    let store = memory()
    try store.addAttachment(
      job: job(), name: "Plan.txt", contentType: "text/plain", data: Data("Plan".utf8))
    let file = try XCTUnwrap(store.attachments(jobID: "job").first)
    XCTAssertThrowsError(try memory().attachmentData(file))
    try Data("Fake".utf8).write(to: store.attachmentDirectory.appending(path: file.id))
    XCTAssertThrowsError(try store.attachmentData(file))
    XCTAssertThrowsError(try store.previewAttachment(file))
  }
  func testFileCountSizeAndUnsafeNamesAreRejectedAndLegacyWireIsUnchanged() throws {
    let store = memory()
    XCTAssertThrowsError(
      try store.addAttachment(
        job: job(), name: "../bad.txt", contentType: "text/plain", data: Data("x".utf8)))
    XCTAssertThrowsError(
      try store.addAttachment(
        job: job(), name: "Large.bin", contentType: "application/octet-stream",
        data: Data(repeating: 1, count: NoteFile.limit + 1)))
    for number in 1...5 {
      try store.addAttachment(
        job: job(), name: "Photo-\(number).jpg", contentType: "image/jpeg", data: Data([1]))
    }
    XCTAssertThrowsError(
      try store.addAttachment(
        job: job(), name: "Sixth.jpg", contentType: "image/jpeg", data: Data([1])))
    let legacy = NoteSubmission(
      text: "Text only", excludeLearning: true, customerId: "a", contextVersion: 1)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    XCTAssertEqual(
      try encoder.encode(legacy), try encoder.encode(NoteWireSubmission(legacy, memory: store)))
  }
  func testFileProtectionOnPhysicalDevice() throws {
    let store = memory()
    try store.addAttachment(
      job: job(), name: "Protected.txt", contentType: "text/plain", data: Data("Private".utf8))
    let file = try XCTUnwrap(store.attachments(jobID: "job").first)
    let values = try FileManager.default.attributesOfItem(
      atPath: store.attachmentDirectory.appending(path: file.id).path)
    guard let protection = values[.protectionKey] as? FileProtectionType else {
      throw XCTSkip(
        "The simulator does not expose iOS file-protection attributes; physical-device verification is required."
      )
    }
    XCTAssertEqual(protection, .complete)
  }

  func testReselectingTheOriginalFileRepairsAnUncertainSaveWithoutDuplicatingTheDraft() throws {
    let store = memory()
    let bytes = Data("Original file".utf8)
    try store.addAttachment(job: job(), name: "Plan.txt", contentType: "text/plain", data: bytes)
    let original = try XCTUnwrap(store.attachments(jobID: "job").first)
    let input = NoteSubmission(
      attachments: [original], text: "", excludeLearning: false, customerId: "a", contextVersion: 1)
    _ = try store.beginNote(jobID: "job", input: input, operation: "retry")
    try Data("Corrupt".utf8).write(to: store.attachmentDirectory.appending(path: original.id))
    XCTAssertThrowsError(try NoteWireSubmission(input, memory: store))
    try store.addAttachment(job: job(), name: "Plan.txt", contentType: "text/plain", data: bytes)
    XCTAssertEqual(store.attachments(jobID: "job"), [original])
    XCTAssertEqual(
      try NoteWireSubmission(input, memory: store).attachments?.first?.dataBase64, bytes)
    XCTAssertEqual(store.pendingNote(jobID: "job")?.operation, "retry")
  }
  func testSavedAttachmentAcknowledgmentMustMatchTheExactPendingContent() throws {
    let store = memory()
    try store.addAttachment(
      job: job(), name: "Plan.txt", contentType: "text/plain", data: Data("Plan".utf8))
    let file = try XCTUnwrap(store.attachments(jobID: "job").first)
    let input = NoteSubmission(
      attachments: [file], text: " Check gate ", excludeLearning: false, customerId: "a",
      contextVersion: 1)
    let saved = SiteNote(id: "note", body: "Check gate", attachments: [file])
    XCTAssertNoThrow(try NoteFile.validateSaved(saved, input: input))
    XCTAssertThrowsError(
      try NoteFile.validateSaved(SiteNote(id: "note", body: "Check gate"), input: input))
    XCTAssertThrowsError(
      try NoteFile.validateSaved(
        SiteNote(id: "note", body: "Other writing", attachments: [file]), input: input))
  }

  func testStoreSendsAndConfirmsAnAttachmentOnlyNote() async throws {
    var expected: NoteFile?
    var sent = false
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        sent = true
        let url = try XCTUnwrap(request.url)
        let note = SiteNote(id: "saved", body: "", attachments: [try XCTUnwrap(expected)])
        let response = try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil))
        return (try JSONEncoder().encode(note), response)
      })
    let store = MargaretStore(session: session)
    store.jobs = [job()]
    try store.memory.addAttachment(
      job: job(), name: "Plan.txt", contentType: "text/plain", data: Data("Plan".utf8))
    expected = store.memory.attachments(jobID: "job").first
    do {
      _ = try await store.saveNote(jobID: "job", text: "")
    } catch {
      XCTFail("Attachment save failed before or after transport: \(error)")
    }
    XCTAssertTrue(sent)
    XCTAssertTrue(store.memory.attachments(jobID: "job").isEmpty)
  }

}
