import XCTest

@testable import Margaret

@MainActor final class VoiceJobTests: XCTestCase {
  let details = VoiceJobDetails(
    customer: "Test customer", title: "Paint gate", site: "Test cottage", trade: "painting")
  func testCompletedCallsRequireValidDetailsAndNeverSaveWithoutConfirmation() async throws {
    var saves = 0
    let api = VoiceAPI { _, _, _ in
      saves += 1
      throw VoiceError.connection
    }
    let transport = VoiceFixtureTransport()
    let jobs = VoiceJobCoordinator(api: api, transport: transport)
    let arguments = try XCTUnwrap(String(data: JSONEncoder().encode(details), encoding: .utf8))
    let item = VoiceWireItem(
      type: "function_call", callID: "call_fixture", name: "prepare_job", arguments: arguments)
    XCTAssertNil(
      VoiceWireEvent(
        type: "response.event",
        event: .init(type: "response.function_call_arguments.done", item: item)
      ).proposal)
    let event = VoiceWireEvent(
      type: "response.event", event: .init(type: "response.output_item.done", item: item))
    let proposal = try XCTUnwrap(event.proposal)
    jobs.receive(proposal)
    jobs.receive(proposal)
    XCTAssertEqual(saves, 0)
    XCTAssertEqual(jobs.proposal?.id, "call_fixture")
    jobs.cancel()
    XCTAssertNil(jobs.proposal)
    XCTAssertEqual(transport.results.last?.status, "cancelled")
    jobs.receive(proposal)
    XCTAssertNil(jobs.proposal)
  }
  func testRetryAfterLostSaveReplyRetainsExactOperationAndDetails() async throws {
    var attempts: [VoiceJobSubmission] = []
    let api = VoiceAPI { _, _, body in
      attempts.append(try XCTUnwrap(body as? VoiceJobSubmission))
      if attempts.count == 1 { throw VoiceError.connection }
      return try JSONEncoder().encode(Job(id: "saved-fixture", title: "Paint gate",
        customer: "Test customer", site: "Test cottage", status: "enquiry"))
    }
    let transport = VoiceFixtureTransport()
    let jobs = VoiceJobCoordinator(api: api, transport: transport)
    jobs.receive(VoiceJobProposal(id: "call_fixture", details: details))
    await jobs.save()
    XCTAssertNotNil(jobs.error)
    XCTAssertNotNil(jobs.proposal)
    XCTAssertTrue(transport.results.isEmpty)
    await jobs.save()
    XCTAssertEqual(attempts.count, 2)
    XCTAssertEqual(attempts[0].operation, attempts[1].operation)
    XCTAssertEqual(attempts[0].job, attempts[1].job)
    XCTAssertNil(jobs.proposal)
    XCTAssertEqual(transport.results.last?.status, "saved")
    XCTAssertEqual(transport.results.last?.jobID, "saved-fixture")
  }
  func testInvalidArgumentsAndUnknownSaveOutcomeCannotClaimCancellation() async throws {
    XCTAssertFalse(VoiceJobDetails(customer: " ", title: "Job", site: "", trade: "painting").valid)
    XCTAssertFalse(
      VoiceJobDetails(customer: "Customer", title: "Job", site: "", trade: "invented").valid)
    let transport = VoiceFixtureTransport()
    let jobs = VoiceJobCoordinator(
      api: VoiceAPI { _, _, _ in throw VoiceError.connection }, transport: transport)
    jobs.receive(VoiceJobProposal(id: "call_fixture", details: details))
    await jobs.save()
    jobs.cancel()
    XCTAssertEqual(transport.results.last?.status, "save_outcome_unknown_check_jobs")
  }
}
