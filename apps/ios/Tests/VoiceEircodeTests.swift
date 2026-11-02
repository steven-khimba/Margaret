import XCTest

@testable import Margaret

@MainActor final class VoiceEircodeTests: XCTestCase {
  func testCompletedChecksAreBoundedAndArgumentDeltasCannotTriggerThem() {
    let item = VoiceWireItem(
      type: "function_call", callID: "format", name: "normalize_eircode",
      arguments: """
        {"customer":"Venue","spoken_code":"dee oh two ex are two ohh"}
        """)
    let done = VoiceWireEvent(
      type: "response.event", event: .init(type: "response.output_item.done", item: item))
    XCTAssertEqual(done.eircodeCheck?.request.spokenCode, "dee oh two ex are two ohh")
    XCTAssertNil(done.addressLookup)
    XCTAssertNil(done.proposal)
    XCTAssertNil(
      VoiceWireEvent(
        type: "response.event",
        event: .init(type: "response.function_call_arguments.done", item: item)
      ).eircodeCheck)
  }
  func testFormatCheckReturnsReadBackWithoutLookingUpOrSavingAndKeepsCustomersSeparate() {
    let transport = VoiceFixtureTransport()
    let checker = VoiceEircodeCoordinator(transport: transport)
    let first = VoiceEircodeCheck(
      id: "one", request: .init(customer: "A", spokenCode: "dee oh two ex are two ohh"))
    checker.receive(first)
    checker.receive(first)
    checker.receive(.init(id: "two", request: .init(customer: "B", spokenCode: "D02 XR20")))
    XCTAssertEqual(transport.resultIDs, ["one", "two"])
    XCTAssertEqual(transport.results.map(\.customer), ["A", "B"])
    XCTAssertEqual(transport.results.last?.eircode, "D02 XR20")
    XCTAssertEqual(
      transport.results.last?.status, "eircode_format_valid_read_back_and_confirm_with_caller")
    XCTAssertNotNil(transport.results.last?.readBack)
    XCTAssertTrue(
      transport.results.allSatisfy { $0.address == nil && $0.jobID == nil && $0.weather == nil })
    checker.close()
    checker.receive(.init(id: "late", request: .init(customer: "C", spokenCode: "D02 XR20")))
    XCTAssertEqual(transport.results.count, 2)
  }
  func testConfirmedCanonicalResultCanUseTheExistingExactAddressLookup() async throws {
    let transport = VoiceFixtureTransport()
    let checker = VoiceEircodeCoordinator(transport: transport)
    var lookups = 0
    let addresses = VoiceAddressCoordinator(
      transport: transport,
      resolver: EircodeLookup(fetch: { code in
        XCTAssertEqual(code, "D02 XR20")
        lookups += 1
        return [
          AddressCandidate(
            address: "Leinster House, Kildare Street, Dublin 2, D02 XR20", countryCode: "IE")
        ]
      }))
    checker.receive(
      .init(
        id: "check", request: .init(customer: "Venue", spokenCode: "dee naught two ex are two ohh"))
    )
    XCTAssertEqual(lookups, 0)
    let code = try XCTUnwrap(transport.results.last?.eircode)
    // After the caller confirms the read-back, the model sends the canonical code to the separate lookup.
    addresses.receive(.init(id: "lookup", request: .init(customer: "Venue", eircode: code)))
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(lookups, 1)
    XCTAssertEqual(transport.results.last?.status, "address_found_confirm_with_caller")
    XCTAssertEqual(transport.results.last?.eircode, code)
    checker.close()
    addresses.close()
  }
  func testBadFormatsAskForRepetitionAndThePerCallBoundStopsLoops() {
    let transport = VoiceFixtureTransport()
    let checker = VoiceEircodeCoordinator(transport: transport)
    checker.receive(
      .init(id: "bad", request: .init(customer: "Venue", spokenCode: "D02 XR two eye")))
    XCTAssertEqual(transport.results.last?.status, "invalid_eircode_ask_to_repeat_seven_characters")
    XCTAssertNil(transport.results.last?.eircode)
    for index in 1...20 {
      checker.receive(
        .init(id: "check-\(index)", request: .init(customer: "Venue", spokenCode: "D02 XR20")))
    }
    XCTAssertEqual(transport.results.last?.status, "eircode_check_limit_enter_address_manually")
    checker.close()
  }
}
