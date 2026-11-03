import XCTest
@testable import Margaret

@MainActor final class CallAttachmentRecoveryTests: XCTestCase {
  private let fixtures = CommercialDocumentTests()
  private let file = LoadedNoteFile(name: "Measurements.txt", contentType: "text/plain", data: Data("900 mm".utf8))
  private func record() throws -> CommercialDocument {
    try JSONDecoder().decode(CommercialDocument.self, from: fixtures.fixture("commercial-document"))
  }
  private func job(_ record: CommercialDocument) -> Job {
    Job(id: record.snapshot.context.jobId, title: record.snapshot.jobTitle,
      customer: record.snapshot.customer.name, site: record.snapshot.jobSite, status: "enquiry",
      customerID: record.snapshot.context.customerId, contextVersion: 1, version: 1)
  }
  private func summary(_ record: CommercialDocument) -> [String: Any] {
    ["id": record.id, "kind": "estimate", "status": "draft", "version": 1, "number": NSNull(),
      "customer_name": record.snapshot.customer.name, "job_title": record.snapshot.jobTitle,
      "total": record.snapshot.total, "currency": "EUR"]
  }
  private func api(_ record: CommercialDocument, pages: DocumentAPI) -> VoiceAPI {
    let selected = job(record)
    var api = VoiceAPI { path, _, _ in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [selected]]) }
      return try JSONEncoder().encode(selected)
    }
    api.documents = pages
    return api
  }
  func testReadsOlderEstimatesAndValidatesPinnedDocumentDirectly() async throws {
    let record = try record()
    var cursors: [String?] = []
    var directReads = 0
    let pages = DocumentAPI { path, _, _, _, query in
      if path == "api/documents/" + record.id {
        directReads += 1
        return try self.fixtures.fixture("commercial-document")
      }
      let cursor = query.first { $0.name == "cursor" }?.value
      cursors.append(cursor)
      XCTAssertEqual(query.first { $0.name == "jobId" }?.value, record.snapshot.context.jobId)
      XCTAssertEqual(query.first { $0.name == "customerId" }?.value, record.snapshot.context.customerId)
      let rows: [[String: Any]] = cursor == nil ? (0..<50).map { index in
        ["id": "newer-\(index)", "kind": "invoice", "status": "draft", "version": 1,
          "number": NSNull(), "customer_name": "Sample", "job_title": "Repair", "total": 100, "currency": "EUR"]
      } : [self.summary(record)]
      var payload: [String: Any] = ["documents": rows, "nextCursor": NSNull()]
      if cursor == nil { payload["nextCursor"] = "00000000-0000-4000-8000-000000000001" }
      return try JSONSerialization.data(withJSONObject: payload)
    }
    let coordinator = CallAttachmentCoordinator(api: api(record, pages: pages), transport: VoiceFixtureTransport())
    coordinator.open(estimate: record)
    await coordinator.load()
    XCTAssertNil(coordinator.error)
    XCTAssertEqual(coordinator.target, record.id)
    XCTAssertEqual(coordinator.estimates.map(\.id), [record.id])
    XCTAssertEqual(directReads, 1)
    XCTAssertEqual(cursors, [nil, "00000000-0000-4000-8000-000000000001"])
    let unpinned = try await CallAttachmentEstimates.load(api: pages, job: job(record), pinnedID: nil)
    XCTAssertEqual(unpinned.map(\.id), [record.id])
  }
  func testPinnedDocumentRemainsSelectedWhenItIsAbsentFromAllListPages() async throws {
    let record = try record()
    let pages = DocumentAPI { path, _, _, _, _ in
      if path == "api/documents/" + record.id { return try self.fixtures.fixture("commercial-document") }
      return Data(#"{"documents":[],"nextCursor":null}"#.utf8)
    }
    let coordinator = CallAttachmentCoordinator(api: api(record, pages: pages), transport: VoiceFixtureTransport())
    coordinator.open(estimate: record)
    await coordinator.load()
    XCTAssertEqual(coordinator.target, record.id)
    XCTAssertEqual(coordinator.estimates.map(\.id), [record.id])
    XCTAssertNil(coordinator.error)
  }
  func testPDFDestinationOverridesUnsubmittedNoteBatchWithoutDiscardingFiles() async throws {
    let record = try record()
    let pages = DocumentAPI { path, _, _, _, _ in
      if path == "api/documents/" + record.id { return try self.fixtures.fixture("commercial-document") }
      return try JSONSerialization.data(withJSONObject: ["documents": [self.summary(record)]])
    }
    let coordinator = CallAttachmentCoordinator(api: api(record, pages: pages), transport: VoiceFixtureTransport())
    coordinator.bindSavedJob(job(record))
    coordinator.open()
    await coordinator.load()
    await coordinator.add { self.file }
    coordinator.caption = "Only the west gate."
    let selectedFile = coordinator.files.first?.id
    coordinator.dismiss()
    coordinator.open(estimate: record)
    await coordinator.load()
    XCTAssertEqual(coordinator.files.first?.id, selectedFile)
    XCTAssertEqual(coordinator.caption, "Only the west gate.")
    XCTAssertFalse(coordinator.attempted)
    XCTAssertEqual(coordinator.target, record.id)
    XCTAssertTrue(coordinator.canSave)
    XCTAssertFalse(coordinator.canChooseAnotherJob)
  }
  func testAttemptedBatchCannotBeRetargetedByOpeningAnEstimate() async throws {
    let record = try record()
    let selected = job(record)
    var writes: [Data] = []
    var api = VoiceAPI { path, method, body in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [selected]]) }
      if method == "GET" { return try JSONEncoder().encode(selected) }
      writes.append(try JSONEncoder().encode(XCTUnwrap(body as? CallAttachmentSave)))
      throw VoiceError.connection
    }
    api.documents = DocumentAPI { _, _, _, _, _ in Data(#"{"documents":[]}"#.utf8) }
    let coordinator = CallAttachmentCoordinator(api: api, transport: VoiceFixtureTransport())
    coordinator.bindSavedJob(selected)
    coordinator.open()
    await coordinator.load()
    await coordinator.add { self.file }
    await coordinator.save()
    coordinator.dismiss()
    coordinator.open(estimate: record)
    await coordinator.load()
    XCTAssertEqual(coordinator.target, "note")
    XCTAssertTrue(coordinator.error?.contains("previous attachment batch") == true)
    await coordinator.save()
    XCTAssertEqual(writes.count, 2)
    XCTAssertEqual(try JSONSerialization.jsonObject(with: writes[0]) as? NSDictionary,
      try JSONSerialization.jsonObject(with: writes[1]) as? NSDictionary)
  }
  func testChangedPinnedDocumentBlocksSavingInsteadOfFallingBackToNote() async throws {
    let record = try record()
    let pages = DocumentAPI { path, _, _, _, _ in
      if path == "api/documents/" + record.id {
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: self.fixtures.fixture("commercial-document"))
          as? [String: Any])
        raw["status"] = "approved"
        return try JSONSerialization.data(withJSONObject: raw)
      }
      return Data(#"{"documents":[]}"#.utf8)
    }
    let coordinator = CallAttachmentCoordinator(api: api(record, pages: pages), transport: VoiceFixtureTransport())
    coordinator.open(estimate: record)
    await coordinator.load()
    await coordinator.add { self.file }
    XCTAssertEqual(coordinator.target, record.id)
    XCTAssertNotNil(coordinator.job)
    XCTAssertFalse(coordinator.canSave)
    XCTAssertNotNil(coordinator.error)
    coordinator.target = "note"
    XCTAssertTrue(coordinator.canSave)
  }
  func testRepeatedCursorIsRejected() async throws {
    let record = try record()
    let pages = DocumentAPI { _, _, _, _, _ in
      Data(#"{"documents":[],"nextCursor":"same"}"#.utf8)
    }
    do {
      _ = try await CallAttachmentEstimates.load(api: pages, job: job(record), pinnedID: nil)
      XCTFail("A repeated cursor must not loop forever")
    } catch DocumentFailure.changed {}
  }
}
