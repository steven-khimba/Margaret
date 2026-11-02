import XCTest

@testable import Margaret

@MainActor final class CallEircodeTests: XCTestCase {
  func testCompletedCodeChecksUpdateTheCallAndCorrectionsRemoveThePreviousAddress() async {
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(
      api: VoiceAPI { _, _, _ in throw VoiceError.connection },
      transport: transport, tone: VoiceFixtureTone(),
      addressLookup: EircodeLookup(fetch: { _ in
        [AddressCandidate(address: "Leinster House, Kildare Street, D02 XR20", countryCode: "IE")]
      }))
    transport.onEvent?(.eircodeCheck(.init(
      id: "check", request: .init(customer: "Venue", spokenCode: "dee oh two ex are two ohh"))))
    XCTAssertEqual(call.eircode.item?.eircode, "D02 XR20")
    XCTAssertEqual(call.eircode.item?.status, .check)
    transport.onEvent?(.address(.init(id: "lookup", request: .init(customer: "Venue", eircode: "D02 XR20"))))
    XCTAssertEqual(call.eircode.item?.status, .lookingUp)
    for _ in 0..<20 { await Task.yield() }
    XCTAssertEqual(call.eircode.item?.status, .found)
    XCTAssertNotNil(call.eircode.item?.address)
    transport.onEvent?(.eircodeCheck(.init(
      id: "correction", request: .init(customer: "Venue", spokenCode: "dee six double you alpha charlie one two"))))
    XCTAssertEqual(call.eircode.item?.eircode, "D6W AC12")
    XCTAssertNil(call.eircode.item?.address)
    transport.onEvent?(.eircodeCheck(.init(
      id: "unclear", request: .init(customer: "Venue", spokenCode: "dee oh two"))))
    XCTAssertNil(call.eircode.item?.eircode)
    XCTAssertEqual(call.eircode.item?.status, .invalid)
    await call.end()
    XCTAssertNil(call.eircode.item)
    transport.onEvent?(.eircodeCheck(.init(
      id: "after-end", request: .init(customer: "Other customer", spokenCode: "D02 XR20"))))
    XCTAssertNil(call.eircode.item)
  }
  func testAnEarlierLookupCannotReplaceANewerCustomersReadBack() async throws {
    var release: CheckedContinuation<[AddressCandidate], Error>?
    let display = CallEircodeState()
    let transport = VoiceFixtureTransport()
    let addresses = VoiceAddressCoordinator(
      transport: transport,
      resolver: EircodeLookup(fetch: { _ in
        try await withCheckedThrowingContinuation { release = $0 }
      }), display: display)
    let checks = VoiceEircodeCoordinator(transport: transport, display: display)
    addresses.receive(.init(id: "old-lookup", request: .init(customer: "Customer A", eircode: "D02 XR20")))
    for _ in 0..<20 { await Task.yield() }
    checks.receive(.init(id: "new-check", request: .init(customer: "Customer B", spokenCode: "D6W AC12")))
    let latest = display.item
    try XCTUnwrap(release).resume(returning: [
      AddressCandidate(address: "Leinster House, Kildare Street, D02 XR20", countryCode: "IE")
    ])
    for _ in 0..<20 { await Task.yield() }
    XCTAssertEqual(display.item, latest)
    XCTAssertEqual(display.item?.customer, "Customer B")
    XCTAssertEqual(display.item?.eircode, "D6W AC12")
    XCTAssertNil(display.item?.address)
    // The transport result still belongs to the original tool ID and label.
    XCTAssertEqual(transport.resultIDs.last, "old-lookup")
    XCTAssertEqual(transport.results.last?.customer, "Customer A")
    addresses.close()
    checks.close()
    XCTAssertNil(display.item)
    XCTAssertNil(CallEircodeState().item)
  }
  func testCaptureEventsRouteThroughSessionAndBothHangupsClearPendingConfirmationWithoutWrites() async throws {
    for remote in [false, true] {
      var requests = 0
      let transport = VoiceFixtureTransport()
      let call = VoiceSession(api: VoiceAPI { _, _, _ in
        requests += 1
        throw VoiceError.connection
      }, transport: transport, tone: VoiceFixtureTone())
      transport.onEvent?(.capture(.init(id: "begin", readback: false,
        request: .init(kind: .eircode, customer: "Venue"))))
      let command = try XCTUnwrap(transport.captureCommands.last)
      transport.onEvent?(.captureBoundary(.init(commandID: command.commandID, endMs: 100)))
      transport.onEvent?(.inputFragment(.init(id: "delta", text: "dee zero two", startMs: 100, endMs: 200)))
      XCTAssertEqual(call.codes.capture?.raw, "dee zero two")
      transport.onEvent?(.capture(.init(id: "show", readback: true,
        request: .init(kind: .eircode, customer: "Venue", value: "D02 XR20",
          confirmationRequired: true, captureID: command.captureID))))
      XCTAssertTrue(call.codes.awaitingConfirmation)
      if remote { transport.onEvent?(.closed) } else { await call.end() }
      XCTAssertNil(call.codes.capture)
      XCTAssertNil(call.codes.readback)
      call.codes.confirm("show")
      transport.onEvent?(.capture(.init(id: "late", readback: false,
        request: .init(kind: .phone, customer: "Another customer"))))
      XCTAssertNil(call.codes.capture)
      XCTAssertEqual(transport.resultIDs, ["begin"])
      XCTAssertEqual(requests, 0)
      XCTAssertEqual(call.phase, .ended)
    }
  }
  func testUnavailableAndLimitedLookupsNeverRetainAMatchedAddress() async {
    let display = CallEircodeState()
    let transport = VoiceFixtureTransport()
    let addresses = VoiceAddressCoordinator(
      transport: transport, resolver: EircodeLookup(fetch: { _ in [] }), display: display)
    for index in 0..<7 {
      addresses.receive(.init(id: "lookup-\(index)", request: .init(customer: "Venue", eircode: "D02 XR20")))
      for _ in 0..<20 { await Task.yield() }
      XCTAssertEqual(display.item?.status, index < 6 ? .manual : .limited)
      XCTAssertNil(display.item?.address)
    }
    addresses.close()
  }
}
