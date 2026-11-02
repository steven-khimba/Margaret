import XCTest

@testable import Margaret

@MainActor final class VoiceAddressTests: XCTestCase {
  func testOnlyCompletedBoundedLookupCallsAreActionable() throws {
    let item = VoiceWireItem(
      type: "function_call", callID: "lookup-1", name: "lookup_eircode",
      arguments: "{\"customer\":\"Test customer\",\"eircode\":\"D02 XR20\"}")
    let completed = VoiceWireEvent(
      type: "response.event", event: .init(type: "response.output_item.done", item: item))
    XCTAssertEqual(completed.addressLookup?.request.eircode, "D02 XR20")
    XCTAssertNil(completed.proposal)
    XCTAssertNil(
      VoiceWireEvent(
        type: "response.event",
        event: .init(type: "response.function_call_arguments.done", item: item)
      ).addressLookup)
    XCTAssertNil(
      VoiceWireEvent(
        type: "response.event",
        event: .init(
          type: "response.output_item.done",
          item:
            .init(
              type: "function_call", callID: "lookup", name: "lookup_eircode",
              arguments: "{\"customer\":\"\",\"eircode\":\"D02 XR20\"}"))
      ).addressLookup)
  }
  func testLookupResultsStayWithTheirCallAndCustomerAndNeverSaveAJob() async throws {
    let transport = VoiceFixtureTransport()
    var lookups = 0
    let coordinator = VoiceAddressCoordinator(
      transport: transport,
      resolver: EircodeLookup(fetch: { _ in
        lookups += 1
        return [
          AddressCandidate(
            address: "Leinster House, Kildare Street, Dublin 2, D02 XR20", countryCode: "IE")
        ]
      }))
    let first = VoiceAddressLookup(id: "one", request: .init(customer: "A", eircode: "D02 XR20"))
    coordinator.receive(first)
    coordinator.receive(first)
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(lookups, 1)
    XCTAssertEqual(transport.resultIDs, ["one"])
    XCTAssertEqual(transport.results.last?.customer, "A")
    XCTAssertEqual(transport.results.last?.eircode, "D02 XR20")
    XCTAssertNil(transport.results.last?.jobID)
    coordinator.receive(.init(id: "two", request: .init(customer: "B", eircode: "D02 XR20")))
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(lookups, 2)  // No reuse of A's lookup, even when the code matches.
    XCTAssertEqual(transport.results.last?.customer, "B")
    XCTAssertEqual(transport.resultIDs, ["one", "two"])
    coordinator.close()
  }
  func testCallEndIgnoresLateLookupAndInvalidCodesDoNotReachApple() async throws {
    var release: CheckedContinuation<[AddressCandidate], Error>?
    let transport = VoiceFixtureTransport()
    let coordinator = VoiceAddressCoordinator(
      transport: transport,
      resolver: EircodeLookup(fetch: { _ in
        try await withCheckedThrowingContinuation { release = $0 }
      }))
    coordinator.receive(.init(id: "invalid", request: .init(customer: "A", eircode: "bad")))
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(transport.results.last?.status, "invalid_eircode_ask_caller_to_repeat")
    coordinator.receive(.init(id: "late", request: .init(customer: "A", eircode: "D02 XR20")))
    await Task.yield()
    coordinator.close()
    try XCTUnwrap(release).resume(returning: [])
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(transport.resultIDs, ["invalid"])
  }
  func testPerCallLookupLimitAndNewSessionDoesNotReuseResults() async {
    let transport = VoiceFixtureTransport()
    var requests = 0
    let resolver = EircodeLookup(fetch: { _ in
      requests += 1
      return []
    })
    let coordinator = VoiceAddressCoordinator(transport: transport, resolver: resolver)
    for index in 0..<7 {
      coordinator.receive(
        .init(id: "lookup-\(index)", request: .init(customer: "A", eircode: "D02 XR20")))
      for _ in 0..<10 { await Task.yield() }
    }
    XCTAssertEqual(requests, 6)
    XCTAssertEqual(transport.results.last?.status, "lookup_limit_enter_address_manually")
    coordinator.close()
    let next = VoiceAddressCoordinator(transport: transport, resolver: resolver)
    next.receive(.init(id: "lookup-0", request: .init(customer: "B", eircode: "D02 XR20")))
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(requests, 7)
    XCTAssertEqual(transport.results.last?.customer, "B")
    next.close()
  }
  func testSessionEndCancelsLookupBeforeTransportCloses() async throws {
    var release: CheckedContinuation<[AddressCandidate], Error>?
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(
      api: VoiceAPI { _, _, _ in throw VoiceError.connection },
      transport: transport, tone: VoiceFixtureTone(),
      addressLookup: EircodeLookup(fetch: { _ in
        try await withCheckedThrowingContinuation { release = $0 }
      }))
    transport.onEvent?(
      .address(.init(id: "late", request: .init(customer: "A", eircode: "D02 XR20"))))
    for _ in 0..<10 { await Task.yield() }
    await call.end()
    try XCTUnwrap(release).resume(returning: [])
    for _ in 0..<10 { await Task.yield() }
    XCTAssertTrue(transport.closed)
    XCTAssertTrue(transport.results.isEmpty)
    XCTAssertEqual(call.phase, .ended)
  }

}
