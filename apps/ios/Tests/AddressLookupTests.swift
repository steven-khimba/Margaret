import XCTest

@testable import Margaret

@MainActor final class AddressLookupTests: XCTestCase {
  let address = "Leinster House\nKildare Street\nDublin 2\nD02 XR20\nIreland"
  func testNormalizationAndEncodedMapsDestination() throws {
    XCTAssertEqual(Eircode.normalize(" d02xr20 \n"), "D02 XR20")
    XCTAssertEqual(Eircode.normalize("d6w ac12"), "D6W AC12")
    for invalid in ["D02", "D02 XR2O", "D00 ABCI", "X99 AB12", "D02 XR200"] {
      XCTAssertNil(Eircode.normalize(invalid))
    }
    XCTAssertEqual(Eircode.find(in: address), "D02 XR20")
    XCTAssertNil(Eircode.mapsURL(address: "  \n"))
    let destination = "A&B #4, Dublin\nD02 XR20?dirflg=w"
    let url = try XCTUnwrap(Eircode.mapsURL(address: destination))
    let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
    XCTAssertEqual(components.host, "maps.apple.com")
    XCTAssertEqual(components.scheme, "https")
    XCTAssertEqual(
      components.queryItems,
      [URLQueryItem(name: "daddr", value: destination), URLQueryItem(name: "dirflg", value: "d")])
  }
  func testOnlyOneCompleteIrishAddressWithExactEircodeCanBeAccepted() async throws {
    let match = try await EircodeLookup(fetch: { _ in
      [AddressCandidate(address: self.address, countryCode: "IE")]
    }).resolve("d02xr20")
    XCTAssertEqual(match.address, address)
    for candidates in [
      [AddressCandidate(address: "Dublin, D02 XR20", countryCode: "IE")],
      [AddressCandidate(address: address, countryCode: "GB")],
      [
        AddressCandidate(
          address: address.replacingOccurrences(of: "XR20", with: "XR21"), countryCode: "IE")
      ],
      [
        AddressCandidate(address: address, countryCode: "IE"),
        AddressCandidate(address: "Other house, Other street, D02 XR20", countryCode: "IE")
      ],
      []
    ] {
      do {
        _ = try await EircodeLookup(fetch: { _ in candidates }).resolve("D02 XR20")
        XCTFail("A coarse, mismatched or ambiguous address was accepted")
      } catch AddressLookupError.noMatch {}
    }
    do {
      _ = try await EircodeLookup(fetch: { _ in
        XCTFail("Invalid code reached provider")
        return []
      }).resolve("bad")
      XCTFail("Invalid code accepted")
    } catch AddressLookupError.invalidCode {}
  }
  func testCancelledLookupCannotFillAChangedCustomerOrEditedAddress() async throws {
    var release: CheckedContinuation<[AddressCandidate], Error>?
    let resolver = EircodeLookup(fetch: { _ in
      try await withCheckedThrowingContinuation { release = $0 }
    })
    let state = AddressLookupState()
    var site = "Customer B manual address"
    state.start(code: "D02 XR20", resolver: resolver) { site = $0.address }
    await Task.yield()
    XCTAssertTrue(state.busy)
    state.cancel()  // User edited the address, changed customer, or left the screen.
    try XCTUnwrap(release).resume(returning: [AddressCandidate(address: address, countryCode: "IE")]
    )
    await Task.yield()
    await Task.yield()
    XCTAssertEqual(site, "Customer B manual address")
    XCTAssertFalse(state.busy)
    XCTAssertNil(state.feedback)
  }
  func testSuccessFillsAddressAndProviderFailureLeavesManualTextAvailable() async throws {
    let state = AddressLookupState()
    var site = ""
    state.start(
      code: "D02 XR20",
      resolver: EircodeLookup(fetch: { _ in
        [AddressCandidate(address: self.address, countryCode: "IE")]
      })
    ) { site = $0.address }
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(site, address)
    XCTAssertTrue(state.found)
    state.start(
      code: "D02 XR20",
      resolver: EircodeLookup(fetch: { _ in throw URLError(.notConnectedToInternet) })
    ) { site = $0.address }
    for _ in 0..<10 { await Task.yield() }
    XCTAssertFalse(state.busy)
    XCTAssertNotNil(state.feedback)
    XCTAssertEqual(site, address)
  }
}
