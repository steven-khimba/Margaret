import XCTest
@testable import Margaret

@MainActor final class CallAttachmentTests: XCTestCase {
  let job = Job(id: "fixture-job", title: "Repair gate", customer: "Sample Customer", site: "Sample cottage",
    status: "enquiry", customerID: "fixture-customer", contextVersion: 1, version: 1)
  let textFile = LoadedNoteFile(name: "Measurements.txt", contentType: "text/plain",
    data: Data("Gate width 900 mm".utf8))
  private func saved(_ body: any Encodable) throws -> Data {
    let input = try XCTUnwrap(body as? CallAttachmentSave)
    return try JSONEncoder().encode(SiteNote(id: "saved-note", body: input.text, attachments: input.files.map {
      NoteFile(id: UUID().uuidString.lowercased(), name: $0.name, contentType: $0.contentType,
        byteCount: $0.byteCount, hash: NoteFile.fingerprint($0.dataBase64))
    }))
  }
  func testLostUploadReplyRetainsExactBatchAndDiscussionWaitsForConfirmedSave() async throws {
    var attempts: [Data] = []
    var calls = 0
    let api = VoiceAPI { [self] path, _, body in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [job]]) }
      if path.hasPrefix("api/jobs/") { return try JSONEncoder().encode(job) }
      if path.hasSuffix("/analyze") {
        return try JSONEncoder().encode(CallAttachmentReading(status: "ready", summary: "The file states 900 mm."))
      }
      attempts.append(try JSONEncoder().encode(XCTUnwrap(body as? CallAttachmentSave)))
      calls += 1
      if calls == 1 { throw VoiceError.connection }
      return try saved(XCTUnwrap(body))
    }
    let transport = VoiceFixtureTransport()
    let coordinator = CallAttachmentCoordinator(api: api, transport: transport)
    coordinator.bindSavedJob(job)
    coordinator.open()
    await coordinator.load()
    await coordinator.add { self.textFile }
    coordinator.caption = "Only estimate the west gate."
    XCTAssertTrue(transport.attachmentContexts.isEmpty)
    await coordinator.save()
    XCTAssertNotNil(coordinator.error)
    XCTAssertNil(coordinator.savedNote)
    XCTAssertTrue(coordinator.frozen)
    XCTAssertTrue(transport.attachmentContexts.isEmpty)
    coordinator.caption = "A late edit must not change an attempted upload."
    await coordinator.save()
    XCTAssertEqual(attempts.count, 2)
    XCTAssertEqual(try JSONSerialization.jsonObject(with: attempts[0]) as? NSDictionary,
      try JSONSerialization.jsonObject(with: attempts[1]) as? NSDictionary)
    XCTAssertTrue(coordinator.delivered)
    XCTAssertFalse(coordinator.presented)
    XCTAssertEqual(transport.attachmentContexts.last?.reading.status, "ready")
    XCTAssertEqual(transport.attachmentContexts.last?.destination, "job_note")
    XCTAssertEqual(transport.attachmentContexts.last?.noteText, "Only estimate the west gate.")
  }
  func testUnavailableReadingStillReportsSavedFilesAndNeverClaimsSeenContents() async throws {
    let api = VoiceAPI { [self] path, _, body in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [job]]) }
      if path.hasPrefix("api/jobs/") { return try JSONEncoder().encode(job) }
      if path.hasSuffix("/analyze") {
        return try JSONEncoder().encode(CallAttachmentReading(status: "unavailable",
          summary: "The file could not be read."))
      }
      return try saved(XCTUnwrap(body))
    }
    let transport = VoiceFixtureTransport()
    let coordinator = CallAttachmentCoordinator(api: api, transport: transport)
    coordinator.bindSavedJob(job)
    coordinator.open()
    await coordinator.load()
    await coordinator.add { self.textFile }
    await coordinator.save()
    XCTAssertNotNil(coordinator.savedNote)
    XCTAssertEqual(transport.attachmentContexts.last?.reading.status, "unavailable")
    XCTAssertTrue(coordinator.delivered)
    coordinator.open()
    coordinator.attachMore()
    XCTAssertFalse(coordinator.frozen)
    XCTAssertNil(coordinator.savedNote)
    XCTAssertTrue(coordinator.files.isEmpty)
    await coordinator.add { self.textFile }
    XCTAssertTrue(coordinator.canSave)
  }
  func testChangingCustomerBeforeSelectionAndHangupCannotDeliverToAnotherCall() async throws {
    var pause: CheckedContinuation<Data, Error>?
    let api = VoiceAPI { [self] path, _, body in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [job]]) }
      if path.hasPrefix("api/jobs/") { return try JSONEncoder().encode(job) }
      if path.hasSuffix("/analyze") { return try await withCheckedThrowingContinuation { pause = $0 } }
      return try saved(XCTUnwrap(body))
    }
    let transport = VoiceFixtureTransport()
    let coordinator = CallAttachmentCoordinator(api: api, transport: transport)
    coordinator.bindSavedJob(job)
    coordinator.open()
    await coordinator.load()
    await coordinator.add { self.textFile }
    let saving = Task { await coordinator.save() }
    for _ in 0..<20 { if pause != nil { break }; await Task.yield() }
    let continuation = try XCTUnwrap(pause)
    coordinator.close()
    continuation.resume(returning: try JSONEncoder().encode(
      CallAttachmentReading(status: "ready", summary: "Old reading")))
    await saving.value
    XCTAssertTrue(transport.attachmentContexts.isEmpty)
    XCTAssertFalse(coordinator.presented)
    XCTAssertTrue(coordinator.files.isEmpty)
  }
  func testFiveFileLimitAndNextEstimateBundleHaveExactContext() async throws {
    var queued: VoiceDocumentAttachmentBundle?
    var api = VoiceAPI { [self] path, _, body in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [job]]) }
      if path.hasPrefix("api/jobs/") { return try JSONEncoder().encode(job) }
      if path.hasSuffix("/analyze") {
        return try JSONEncoder().encode(CallAttachmentReading(status: "ready", summary: "Measurements supplied."))
      }
      return try saved(XCTUnwrap(body))
    }
    api.documents = DocumentAPI { _, _, _, _, _ in Data(#"{"documents":[]}"#.utf8) }
    let transport = VoiceFixtureTransport()
    let coordinator = CallAttachmentCoordinator(api: api, transport: transport)
    coordinator.bindSavedJob(job)
    coordinator.queue = { queued = $0 }
    coordinator.open()
    await coordinator.load()
    for _ in 0..<6 { await coordinator.add { self.textFile } }
    XCTAssertEqual(coordinator.files.count, 5)
    XCTAssertNotNil(coordinator.error)
    coordinator.target = "next"
    await coordinator.save()
    XCTAssertEqual(queued?.context, .job(job))
    XCTAssertEqual(queued?.files.count, 5)
    XCTAssertEqual(transport.attachmentContexts.last?.destination, "queued_for_next_estimate")
    XCTAssertNil(transport.attachmentContexts.last?.estimateId)
  }
  func testStaleCustomerCannotBeSelectedOrReceiveFiles() async throws {
    var writes = 0
    let api = VoiceAPI { [self] path, method, _ in
      if method == "POST" { writes += 1 }
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [job]]) }
      var changed = job
      changed.customerID = "another-customer"
      changed.contextVersion = 2
      return try JSONEncoder().encode(changed)
    }
    let coordinator = CallAttachmentCoordinator(api: api, transport: VoiceFixtureTransport())
    coordinator.bindSavedJob(job)
    coordinator.open()
    await coordinator.load()
    XCTAssertNil(coordinator.job)
    XCTAssertNotNil(coordinator.error)
    await coordinator.add { self.textFile }
    await coordinator.save()
    XCTAssertEqual(writes, 0)
  }
  func testPanelCanCloseDuringUploadAndHangupNeverWaitsForIt() async throws {
    var resume: CheckedContinuation<Data, Error>?
    var submission: (any Encodable)?
    var analyses = 0
    let api = VoiceAPI { [self] path, _, body in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [job]]) }
      if path.hasPrefix("api/jobs/") { return try JSONEncoder().encode(job) }
      if path.hasSuffix("/analyze") { analyses += 1; throw VoiceError.connection }
      submission = body
      return try await withCheckedThrowingContinuation { resume = $0 }
    }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    call.attachments.bindSavedJob(job)
    call.attachments.open()
    await call.attachments.load()
    await call.attachments.add { self.textFile }
    let save = Task { await call.attachments.save() }
    for _ in 0..<20 { if resume != nil { break }; await Task.yield() }
    let continuation = try XCTUnwrap(resume)
    call.attachments.dismiss()
    XCTAssertFalse(call.attachments.presented)
    XCTAssertTrue(call.attachments.saving)
    transport.onEvent?(.note(.init(id: "competing", details: .init(action: "add", noteId: nil, text: "Note"))))
    XCTAssertEqual(transport.results.last?.status, "busy_reviewing_attachments")
    transport.onEvent?(.endCall("goodbye"))
    XCTAssertTrue(transport.closed)
    continuation.resume(returning: try saved(XCTUnwrap(submission)))
    await save.value
    XCTAssertEqual(analyses, 0)
    XCTAssertTrue(transport.attachmentContexts.isEmpty)
  }
  func testNextEstimateReceivesFilesOnceAndRetainsTheirExactJobContext() async throws {
    let fixtures = CommercialDocumentTests()
    let chosen = fixtures.documentJob()
    var writes: [Data] = []
    var api = VoiceAPI { [self] path, _, body in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [chosen]]) }
      if path.hasPrefix("api/jobs/") { return try JSONEncoder().encode(chosen) }
      if path.hasSuffix("/analyze") {
        return try JSONEncoder().encode(CallAttachmentReading(status: "ready", summary: "Supplied measurements."))
      }
      return try saved(XCTUnwrap(body))
    }
    api.documents = DocumentAPI { path, _, body, _, _ in
      switch path {
      case "api/bootstrap": return try JSONEncoder().encode(["jobs": [chosen]])
      case "api/document-profile": return try fixtures.fixture("document-profile")
      case "api/document-templates": return try fixtures.fixture("document-templates")
      case "api/documents":
        if let body {
          writes.append(body)
          return try self.documentReply(fixtures, input: body)
        }
        return Data(#"{"documents":[]}"#.utf8)
      default: return try fixtures.fixture("document-preview", ext: "pdf")
      }
    }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    call.attachments.bindSavedJob(chosen)
    call.attachments.open()
    await call.attachments.load()
    await call.attachments.add { self.textFile }
    call.attachments.target = "next"
    await call.attachments.save()
    let details = VoiceDocumentDetails(kind: "estimate", workDescription: "Repair gate", notes: "",
      lines: [.init(description: "Work", quantity: "1", unitPrice: "100")])
    transport.onEvent?(.commercial(.init(id: "estimate", document: details)))
    await call.commercial.draft?.load()
    XCTAssertNotNil(call.commercial.draft?.pdf)
    let written = try XCTUnwrap(writes.first)
    let input = try XCTUnwrap(JSONSerialization.jsonObject(with: written) as? [String: Any])
    XCTAssertEqual((input["attachments"] as? [[String: Any]])?.count, 1)
    XCTAssertNil(call.commercial.attachmentsForActiveJob())
    await call.end()
  }
  private func documentReply(_ fixtures: CommercialDocumentTests, input: Data) throws -> Data {
    let write = try XCTUnwrap(JSONSerialization.jsonObject(with: input) as? [String: Any])
    let files = write["attachments"] as? [[String: String]] ?? []
    var response = try XCTUnwrap(JSONSerialization.jsonObject(with: fixtures.fixture("commercial-document"))
      as? [String: Any])
    var snapshot = try XCTUnwrap(response["snapshot"] as? [String: Any])
    snapshot["attachments"] = files.map { file in
      ["noteId": file["noteId"] ?? "", "fileId": file["fileId"] ?? "", "name": textFile.name,
        "contentType": textFile.contentType, "byteCount": textFile.data.count,
        "hash": NoteFile.fingerprint(textFile.data)] as [String: Any]
    }
    response["snapshot"] = snapshot
    return try JSONSerialization.data(withJSONObject: response)
  }
}

@MainActor extension CallAttachmentTests {
  func testExistingEstimateLostReplyReplaysExactVersionAndKeepsOriginalContent() async throws {
    let fixtures = CommercialDocumentTests()
    let original = try JSONDecoder().decode(CommercialDocument.self, from: fixtures.fixture("commercial-document"))
    let chosen = Job(id: original.snapshot.context.jobId, title: original.snapshot.jobTitle,
      customer: original.snapshot.customer.name, site: original.snapshot.jobSite, status: "enquiry",
      customerID: original.snapshot.context.customerId, contextVersion: original.snapshot.context.contextVersion,
      version: original.snapshot.context.jobVersion)
    var attempts: [Data] = []
    var reads = 0
    var api = VoiceAPI { [self] _, _, body in try saved(XCTUnwrap(body)) }
    api.documents = DocumentAPI { path, method, body, _, _ in
      if path == "api/document-profile" { return try fixtures.fixture("document-profile") }
      if method == "GET" { reads += 1; return try fixtures.fixture("commercial-document") }
      let body = try XCTUnwrap(body)
      attempts.append(body)
      if attempts.count == 1 { throw VoiceError.connection }
      let edit = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
      let input = try JSONSerialization.data(withJSONObject: XCTUnwrap(edit["input"]))
      var result = try XCTUnwrap(JSONSerialization.jsonObject(with: self.documentReply(fixtures, input: input))
        as? [String: Any])
      result["version"] = original.version + 1
      return try JSONSerialization.data(withJSONObject: result)
    }
    let writer = CallAttachmentWriter(api: api, job: chosen, files: [CallPickedFile(file: textFile)],
      target: original.id, text: "Measurements")
    try await writer.saveNote()
    let bundle = try await writer.bundle()
    do { try await writer.saveEstimate(bundle); XCTFail("Expected a lost reply") } catch {
      XCTAssertNotNil(writer.note)
      XCTAssertNil(writer.estimate)
    }
    try await writer.saveEstimate(bundle)
    XCTAssertEqual(reads, 1)
    XCTAssertEqual(attempts.count, 2)
    XCTAssertEqual(try JSONSerialization.jsonObject(with: attempts[0]) as? NSDictionary,
      try JSONSerialization.jsonObject(with: attempts[1]) as? NSDictionary)
    XCTAssertEqual(writer.estimate?.snapshot.workDescription, original.snapshot.workDescription)
    XCTAssertEqual(writer.estimate?.snapshot.total, original.snapshot.total)
    XCTAssertEqual(writer.estimate?.snapshot.attachments?.map(\.input), bundle.files)
  }

}
