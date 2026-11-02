import AuthenticationServices
import XCTest

@testable import Margaret

@MainActor final class GmailFixture {
  var connected = false
  var available = true
  var failRead = false
  var failDisconnect = false
  var starts = 0
  var cancellations = 0
  let state = String(repeating: "a", count: 72)
  let base: URL
  init() throws { base = try XCTUnwrap(URL(string: "https://gmail-fixture.example.test")) }
  func callback(_ result: String, state: String? = nil) throws -> URL {
    try XCTUnwrap(
      URL(string: "ie.margaret.app://gmail?state=\(state ?? self.state)&result=\(result)"))
  }
  func api() -> GmailAPI {
    GmailAPI(
      baseURL: base,
      status: {
        if self.failRead { throw URLError(.notConnectedToInternet) }
        return GmailStatus(
          available: self.available, connected: self.connected,
          email: self.connected ? "garden@example.test" : nil)
      },
      start: {
        self.starts += 1
        let url = try XCTUnwrap(
          URL(string: self.base.absoluteString + "/oauth/google/start?state=" + self.state))
        return GmailAttempt(url: url, state: self.state)
      },
      cancel: { state in
        XCTAssertEqual(state, self.state)
        self.cancellations += 1
        return GmailAcknowledgement(success: true)
      },
      disconnect: {
        self.connected = false
        if self.failDisconnect { throw URLError(.networkConnectionLost) }
        return GmailAcknowledgement(success: true)
      })
  }
  func model(owner: Bool = true, authorize: @escaping (URL) async throws -> URL) -> GmailConnection {
    GmailConnection(api: api(), owner: owner, business: "Garden care", authorize: authorize)
  }
}

@MainActor final class GmailConnectionTests: XCTestCase {
  func testConsentRefreshesServerStatusAndDisconnectClearsIt() async throws {
    let fixture = try GmailFixture()
    let model = fixture.model { url in
      XCTAssertEqual(url.host, fixture.base.host)
      fixture.connected = true
      return try fixture.callback("connected")
    }
    await model.refresh()
    XCTAssertEqual(model.status?.connected, false)
    await model.connect()
    XCTAssertEqual(model.status?.email, "garden@example.test")
    XCTAssertTrue(model.verified)
    XCTAssertNil(model.error)
    await model.disconnect()
    XCTAssertEqual(model.status?.connected, false)
    XCTAssertNil(model.status?.email)
  }
  func testBrowserCancellationCleansAttemptAndRetainsCurrentMailbox() async throws {
    let fixture = try GmailFixture()
    fixture.connected = true
    let model = fixture.model { _ in throw ASWebAuthenticationSessionError(.canceledLogin) }
    await model.refresh()
    await model.connect()
    XCTAssertEqual(fixture.cancellations, 1)
    XCTAssertEqual(model.status?.email, "garden@example.test")
    XCTAssertEqual(model.notice, "Gmail connection cancelled.")
    XCTAssertNil(model.error)
  }
  func testForgedCallbackAndUnconfirmedServerStatusCannotClaimSuccess() async throws {
    let fixture = try GmailFixture()
    let forged = fixture.model { _ in try fixture.callback("connected", state: "wrong") }
    await forged.refresh()
    await forged.connect()
    XCTAssertEqual(forged.status?.connected, false)
    XCTAssertNotNil(forged.error)
    XCTAssertEqual(fixture.cancellations, 1)
    let unconfirmed = fixture.model { _ in try fixture.callback("connected") }
    await unconfirmed.refresh()
    await unconfirmed.connect()
    XCTAssertNotNil(unconfirmed.error)
    XCTAssertEqual(unconfirmed.status?.connected, false)
  }
  func testUnknownDisconnectRequiresStatusCheckBeforeAnotherMutation() async throws {
    let fixture = try GmailFixture()
    fixture.connected = true
    fixture.failDisconnect = true
    let model = fixture.model { _ in try fixture.callback("connected") }
    await model.refresh()
    await model.disconnect()
    XCTAssertFalse(model.verified)
    XCTAssertNotNil(model.error)
    await model.connect()
    XCTAssertEqual(fixture.starts, 0)
    await model.refresh()
    XCTAssertTrue(model.verified)
    XCTAssertEqual(model.status?.connected, false)
  }
  func testOwnerAndAvailabilityGateConnectAndFailuresKeepStatusUnknown() async throws {
    let fixture = try GmailFixture()
    let crew = fixture.model(owner: false) { _ in try fixture.callback("connected") }
    await crew.refresh()
    await crew.connect()
    XCTAssertNil(crew.status)
    fixture.available = false
    let owner = fixture.model { _ in try fixture.callback("connected") }
    await owner.refresh()
    await owner.connect()
    XCTAssertEqual(fixture.starts, 0)
    fixture.failRead = true
    await owner.refresh()
    XCTAssertFalse(owner.verified)
    XCTAssertNotNil(owner.error)
  }
  func testCallbackRejectsWrongDestinationAndRepeatedState() throws {
    let fixture = try GmailFixture()
    for raw in [
      "https://gmail?state=\(fixture.state)&result=connected",
      "ie.margaret.app://auth?state=\(fixture.state)&result=connected",
      "ie.margaret.app://gmail?state=\(fixture.state)&state=\(fixture.state)&result=connected"
    ] {
      XCTAssertThrowsError(
        try GmailConnection.result(XCTUnwrap(URL(string: raw)), state: fixture.state))
    }
  }
  func testBoundAPIRejectsChangedBusinessBeforeRequestAndLateResponse() async throws {
    let fixture = try GmailFixture()
    var held: CheckedContinuation<(Data, URLResponse), Error>?
    var calls = 0
    let session = AuthSession(
      serviceURL: fixture.base,
      transport: { _ in
        calls += 1
        return try await withCheckedThrowingContinuation { held = $0 }
      })
    session.user = AuthUser(id: "owner", email: "owner@example.test")
    session.businessID = "one"
    let api = session.gmailAPI()
    let read = Task { try await api.status() }
    for _ in 0..<100 {
      if held != nil { break }
      try await Task.sleep(for: .milliseconds(5))
    }
    session.businessID = "two"
    let response = try XCTUnwrap(
      HTTPURLResponse(url: fixture.base, statusCode: 200, httpVersion: nil, headerFields: nil))
    try XCTUnwrap(held).resume(
      returning: (Data("{\"available\":true,\"connected\":false,\"email\":null}".utf8), response))
    do {
      _ = try await read.value
      XCTFail("Accepted old business response")
    } catch is CancellationError {}
    do {
      _ = try await api.start()
      XCTFail("Started for a changed business")
    } catch is CancellationError {}
    XCTAssertEqual(calls, 1)
  }
}
