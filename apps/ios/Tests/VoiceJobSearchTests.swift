import WebRTC
import XCTest

@testable import Margaret

@MainActor final class VoiceJobSearchTests: XCTestCase {
  private let request = VoiceJobSearchRequest(
    terms: ["Cork", "oak"], scheduledFrom: nil, scheduledBefore: nil,
    includeArchived: true, offset: 0)
  private let reply = Data(
    """
    {"jobs":[{"id":"cork-oak","customer_id":"customer-1","context_version":2,
    "title":"Tree removal","customer":"Fixture customer","site":"Cork","trade":"tree_garden",
    "status":"completed","scheduled_at":"2026-08-12T09:00:00.000Z","time_zone":"Europe/Dublin",
    "duration_minutes":60,"archived_at":"2026-09-01T00:00:00.000Z",
    "noteExcerpts":["Cut down the oak tree."]}],
    "total":1,"nextOffset":null,"dateBasis":"scheduled_at","terms":["Cork","oak"],
    "scheduledFrom":null,"scheduledBefore":null,"includeArchived":true,"offset":0}
    """.utf8)

  func testNativeTransportDispatchesOnlyCompletedBoundedSearchCalls() async throws {
    let native = NativeVoiceTransport()
    let peer = try XCTUnwrap(
      RTCPeerConnectionFactory().peerConnection(
        with: RTCConfiguration(),
        constraints: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil),
        delegate: nil))
    defer {
      peer.close()
      native.close()
    }
    let channel = try XCTUnwrap(
      peer.dataChannel(forLabel: "search-fixture", configuration: RTCDataChannelConfiguration()))
    let received = expectation(description: "Search dispatched")
    native.onEvent = { event in
      guard case .jobSearch(let call) = event else {
        XCTFail("Expected search event")
        return
      }
      XCTAssertEqual(call.id, "search-1")
      XCTAssertEqual(call.request?.terms, ["Cork", "oak"])
      received.fulfill()
    }
    let arguments = try XCTUnwrap(String(data: JSONEncoder().encode(request), encoding: .utf8))
    func data(_ type: String) throws -> Data {
      try JSONSerialization.data(withJSONObject: [
        "type": "response.event",
        "event": [
          "type": type,
          "item": [
            "type": "function_call", "name": "search_jobs", "call_id": "search-1",
            "arguments": arguments
          ]
        ]
      ])
    }
    XCTAssertNil(
      VoiceWireEvent.decode(try data("response.function_call_arguments.done"))?.jobSearchCall)
    let done = try data("response.output_item.done")
    XCTAssertNil(VoiceWireEvent.decode(done, isBinary: true))
    native.dataChannel(channel, didReceiveMessageWith: RTCDataBuffer(data: done, isBinary: false))
    await fulfillment(of: [received], timeout: 2)
    XCTAssertFalse(
      VoiceJobSearchRequest(
        terms: [""], scheduledFrom: nil, scheduledBefore: nil, includeArchived: true, offset: 0
      ).valid)
  }

  func testSearchUsesCapturedAPIResumesWithResultsAndDeduplicates() async throws {
    var searches = 0
    let api = VoiceAPI { path, method, body in
      searches += 1
      XCTAssertEqual(path, "api/voice/jobs/search")
      XCTAssertEqual(method, "POST")
      let query = try XCTUnwrap(body as? VoiceJobSearchRequest)
      XCTAssertEqual(query.terms, ["Cork", "oak"])
      let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(query))
      let object = try XCTUnwrap(encoded as? [String: Any])
      XCTAssertTrue(object["scheduledFrom"] is NSNull)
      XCTAssertTrue(object["scheduledBefore"] is NSNull)
      return self.reply
    }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    transport.onEvent?(.jobSearch(.init(id: "search", request: request)))
    transport.onEvent?(.jobSearch(.init(id: "search", request: request)))
    for _ in 0..<30 { await Task.yield() }
    XCTAssertEqual(searches, 1)
    XCTAssertEqual(transport.resultIDs, ["search"])
    XCTAssertEqual(transport.results.first?.status, "job_search_results")
    XCTAssertEqual(transport.results.first?.jobSearch?.total, 1)
    let match = try XCTUnwrap(transport.results.first?.jobSearch?.jobs.first)
    XCTAssertEqual(match.id, "cork-oak")
    XCTAssertEqual(match.customerID, "customer-1")
    XCTAssertEqual(match.contextVersion, 2)
    XCTAssertEqual(match.scheduledAt, "2026-08-12T09:00:00.000Z")
    XCTAssertEqual(match.noteExcerpts, ["Cut down the oak tree."])
    await call.end()
  }

  func testEndingCallDropsLateResultsAndFailuresAreNotEmptySearches() async throws {
    var release: CheckedContinuation<Data, Error>?
    let transport = VoiceFixtureTransport()
    let api = VoiceAPI { _, _, _ in
      try await withCheckedThrowingContinuation { release = $0 }
    }
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    transport.onEvent?(.jobSearch(.init(id: "late", request: request)))
    for _ in 0..<20 { await Task.yield() }
    await call.end()
    try XCTUnwrap(release).resume(returning: reply)
    for _ in 0..<20 { await Task.yield() }
    XCTAssertTrue(transport.results.isEmpty)
    let failed = VoiceFixtureTransport()
    let coordinator = VoiceJobSearchCoordinator(
      api: VoiceAPI { _, _, _ in throw VoiceError.connection }, transport: failed)
    coordinator.receive(.init(id: "failure", request: request))
    for _ in 0..<20 { await Task.yield() }
    XCTAssertEqual(failed.results.first?.status, "job_search_unavailable")
    XCTAssertNil(failed.results.first?.jobSearch)
    coordinator.close()
  }

  func testMalformedAndReversedSearchArgumentsResumeWithClarification() throws {
    let transport = VoiceFixtureTransport()
    let coordinator = VoiceJobSearchCoordinator(
      api: VoiceAPI { _, _, _ in
        XCTFail("Malformed search must not reach the API")
        throw VoiceError.connection
      }, transport: transport)
    let wire = VoiceWireEvent(
      type: "response.event",
      event: .init(
        type: "response.output_item.done",
        item: .init(
          type: "function_call", callID: "malformed", name: "search_jobs", arguments: "{bad json}"))
    )
    let call = try XCTUnwrap(wire.jobSearchCall)
    XCTAssertNil(call.request)
    coordinator.receive(call)
    let reversed = VoiceJobSearchRequest(
      terms: ["oak"], scheduledFrom: "2026-09-01T00:00:00Z",
      scheduledBefore: "2026-08-01T00:00:00Z", includeArchived: true, offset: 0)
    XCTAssertFalse(reversed.valid)
    coordinator.receive(.init(id: "reversed", request: reversed))
    XCTAssertEqual(transport.results.map(\.status), ["clarify_job_search", "clarify_job_search"])
    XCTAssertTrue(
      VoiceJobSearchRequest(
        terms: ["oak"], scheduledFrom: nil, scheduledBefore: nil,
        includeArchived: true, offset: 10020
      ).valid)
    coordinator.close()
  }

  func testActualEscapedToolFrameIsBoundedAndContinuationTracksReturnedJobs() throws {
    let match = VoiceJobSearchRecord(
      id: "cork-oak", customerID: "customer-1", contextVersion: 1,
      title: String(repeating: "\"", count: 200), customer: "Fixture",
      site: String(repeating: "\\", count: 500),
      trade: "tree_garden", status: "completed", scheduledAt: nil, timeZone: "Europe/Dublin",
      durationMinutes: nil, archivedAt: nil,
      noteExcerpts: Array(repeating: String(repeating: "\u{0}", count: 600), count: 3))
    let result = VoiceJobSearchResult(
      jobs: Array(repeating: match, count: 20), total: 120, nextOffset: nil,
      dateBasis: "scheduled_at",
      terms: ["oak"], scheduledFrom: nil, scheduledBefore: nil, includeArchived: true, offset: 100)
    let original = try VoiceToolResult.encoded(
      callID: "search", output: VoiceToolOutput(status: "job_search_results", jobSearch: result))
    XCTAssertGreaterThan(original.count, 32768)
    let output = try boundedJobSearchOutput(
      callID: "search", status: "job_search_results", result: result)
    let page = try XCTUnwrap(output.jobSearch)
    XCTAssertLessThanOrEqual(
      try VoiceToolResult.encoded(callID: "search", output: output).count, 32768)
    XCTAssertGreaterThan(page.jobs.count, 0)
    XCTAssertLessThan(page.jobs.count, 20)
    XCTAssertEqual(page.nextOffset, 100 + page.jobs.count)
    XCTAssertEqual(page.total, 120)
    XCTAssertEqual(result.jobs.count, 20)
  }
}
