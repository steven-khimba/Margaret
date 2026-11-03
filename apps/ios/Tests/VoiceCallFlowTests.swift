import XCTest
@testable import Margaret

@MainActor final class VoiceCallFlowTests: XCTestCase {
  private let job = Job(id: "saved-job", title: "Remove stump", customer: "Sample Customer",
    site: "Sample cottage", status: "enquiry", customerID: "saved-customer", contextVersion: 1, version: 1)
  private let jobDetails = VoiceJobDetails(customer: "Sample Customer", title: "Remove stump",
    site: "Sample cottage", trade: "tree_garden", phone: "0871234567")
  private let scheduleDetails = VoiceScheduleDetails(scheduledAt: "2026-11-05T08:00:00Z",
    timeZone: "Europe/Dublin", durationMinutes: 240)
  private let documentDetails = VoiceDocumentDetails(kind: "estimate", workDescription: "Remove stump", notes: "",
    lines: [.init(description: "Work", quantity: "1", unitPrice: "250")])

  func testNewJobBecomesActiveBeforeSavedToolResultAndPinnedCallsNeverSwitchCustomer() async throws {
    for pinned in [false, true] {
      let transport = VoiceFixtureTransport()
      var writes = 0
      var api = VoiceAPI { [self] path, _, _ in
        writes += 1
        XCTAssertEqual(path, "api/voice/jobs")
        return try JSONEncoder().encode(job)
      }
      api.documents = DocumentAPI { _, _, _, _, _ in throw VoiceError.connection }
      if pinned { api.context = .init(customerId: "original-customer", jobId: "original-job", contextVersion: 3) }
      let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
      transport.onEvent?(.job(.init(id: "new", details: jobDetails)))
      XCTAssertEqual(writes, 0)
      await call.saveJob()
      XCTAssertEqual(transport.results.last?.status, "saved")
      XCTAssertEqual(call.commercial.context, pinned ? api.context : .job(job))
      transport.onEvent?(.commercial(.init(id: "estimate", document: documentDetails)))
      XCTAssertNotNil(call.commercial.draft)
      call.commercial.finish(status: "cancelled")
      transport.onEvent?(.schedule(.init(id: "time", details: scheduleDetails)))
      XCTAssertNotNil(call.schedule.pending)
      await call.end()
    }
  }
  func testSpokenJobConfirmationSkipsSheetAndUnknownSaveOffersSameOperationRetry() async throws {
    let transport = VoiceFixtureTransport()
    var attempts: [VoiceJobSubmission] = []
    let call = VoiceSession(api: VoiceAPI { [self] _, _, body in
      attempts.append(try XCTUnwrap(body as? VoiceJobSubmission))
      if attempts.count == 1 { throw VoiceError.connection }
      return try JSONEncoder().encode(job)
    }, transport: transport, tone: VoiceFixtureTone())
    var details = jobDetails
    details.spokenConfirmation = true
    transport.onEvent?(.job(.init(id: "spoken", details: details)))
    XCTAssertFalse(call.jobs.showReview)
    for _ in 0..<100 where call.jobError == nil { await Task.yield() }
    XCTAssertTrue(call.jobs.showReview)
    await call.saveJob()
    XCTAssertEqual(attempts.count, 2)
    XCTAssertEqual(attempts.first?.operation, attempts.last?.operation)
    XCTAssertEqual(transport.results.last?.status, "saved")
    XCTAssertEqual(call.commercial.context, .job(job))
  }
  func testSavedJobScheduleNeedsNoPickerAndLostReplyRetainsExactOperation() async throws {
    let transport = VoiceFixtureTransport()
    var attempts: [Data] = []
    let api = VoiceAPI { [self] path, _, body in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [job]]) }
      if path.hasPrefix("api/jobs/") { return try JSONEncoder().encode(job) }
      XCTAssertEqual(path, "api/voice/schedule")
      attempts.append(try JSONEncoder().encode(XCTUnwrap(body as? VoiceScheduleSubmission)))
      if attempts.count == 1 { throw VoiceError.connection }
      return try JSONEncoder().encode(job)
    }
    let schedule = VoiceScheduleCoordinator(api: api, transport: transport)
    schedule.bindSavedJob(job)
    schedule.receive(.init(id: "time", details: scheduleDetails), busy: false)
    await schedule.load()
    XCTAssertEqual(schedule.selected?.id, job.id)
    XCTAssertEqual(schedule.durationMinutes, 240)
    XCTAssertTrue(transport.results.isEmpty)
    await schedule.save()
    XCTAssertNotNil(schedule.error)
    XCTAssertTrue(schedule.attempted)
    XCTAssertNotNil(schedule.pending)
    schedule.date = Date() // A retry still uses the exact reviewed submission.
    await schedule.save()
    let first = try JSONSerialization.jsonObject(with: XCTUnwrap(attempts.first)) as? NSDictionary
    let last = try JSONSerialization.jsonObject(with: XCTUnwrap(attempts.last)) as? NSDictionary
    XCTAssertEqual(first, last)
    XCTAssertNil(schedule.pending)
    XCTAssertEqual(transport.results.last?.status, "planned_time_saved")
  }
  func testCaptureClosesForReviewAndGoodbyeClearsUnsavedReviewImmediately() async {
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: VoiceAPI { _, _, _ in throw VoiceError.connection },
      transport: transport, tone: VoiceFixtureTone())
    transport.onEvent?(.capture(.init(id: "capture", readback: false,
      request: .init(kind: .phone, customer: "Sample Customer"))))
    XCTAssertNotNil(call.codes.capture)
    transport.onEvent?(.job(.init(id: "new", details: jobDetails)))
    XCTAssertNil(call.codes.capture)
    XCTAssertNotNil(call.pendingJob)
    transport.onEvent?(.endCall("goodbye"))
    XCTAssertTrue(transport.closed)
    XCTAssertTrue(call.endedByMargaret)
    XCTAssertNil(call.pendingJob)
    XCTAssertFalse(transport.results.contains { $0.status == "saved" })
    await call.end()
  }
  func testSaveThenEstimateOpensPDFAndHandsOffToPlannedTimeWithoutAnotherPicker() async throws {
    let fixtures = CommercialDocumentTests()
    let savedJob = fixtures.documentJob()
    let transport = VoiceFixtureTransport()
    var api = VoiceAPI { path, _, _ in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [savedJob]]) }
      return try JSONEncoder().encode(savedJob)
    }
    api.documents = DocumentAPI { path, _, _, _, _ in
      switch path {
      case "api/document-profile": return try fixtures.fixture("document-profile")
      case "api/document-templates": return try fixtures.fixture("document-templates")
      case "api/bootstrap": return try JSONEncoder().encode(["jobs": [savedJob]])
      case "api/documents": return try fixtures.fixture("commercial-document")
      default: return try fixtures.fixture("document-preview", ext: "pdf")
      }
    }
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    transport.onEvent?(.job(.init(id: "new", details: jobDetails)))
    await call.saveJob()
    transport.onEvent?(.commercial(.init(id: "estimate", document: documentDetails)))
    let draft = try XCTUnwrap(call.commercial.draft)
    await draft.load()
    XCTAssertNotNil(draft.pdf)
    draft.appeared(key: draft.reviewKey)
    XCTAssertEqual(transport.results.last?.status, "draft_saved_pdf_displayed")
    transport.onEvent?(.schedule(.init(id: "time", details: scheduleDetails)))
    XCTAssertNil(call.commercial.pending)
    XCTAssertNotNil(call.schedule.pending)
    await call.schedule.load()
    XCTAssertEqual(call.schedule.selected?.id, savedJob.id)
    await call.end()
  }
  func testExplicitNullCanRemoveAPlanButMissingFieldsCannot() throws {
    let change = VoiceScheduleChange(customerId: "customer", contextVersion: 1, version: 1,
      scheduledAt: nil, timeZone: "Europe/Dublin", durationMinutes: nil)
    let raw = try JSONEncoder().encode(change)
    let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
    XCTAssertTrue(fields["scheduledAt"] is NSNull)
    XCTAssertTrue(fields["durationMinutes"] is NSNull)
    XCTAssertThrowsError(try JSONDecoder().decode(VoiceScheduleDetails.self,
      from: Data(#"{"timeZone":"Europe/Dublin","durationMinutes":null}"#.utf8)))
  }
  func testNotesAndCaptureStopAreRoutedFromCompletedNativeWireEvents() throws {
    let note = VoiceWireEvent(type: "response.event", event: .init(type: "response.output_item.done",
      item: .init(type: "function_call", callID: "note", name: "prepare_note",
        arguments: #"{"action":"add","text":"Use the side gate","noteId":null}"#)))
    guard case .note(let routed) = note.action else { XCTFail("Note did not reach editor"); return }
    XCTAssertEqual(routed.details?.text, "Use the side gate")
    let stop = VoiceWireEvent(type: "response.event", event: .init(type: "response.output_item.done",
      item: .init(type: "function_call", callID: "stop", name: "end_code_capture", arguments: "{}")))
    XCTAssertEqual(stop.endCaptureID, "stop")
    XCTAssertNil(stop.endCallID)
  }
}
