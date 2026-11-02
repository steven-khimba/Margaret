import XCTest
@testable import Margaret

@MainActor final class VoiceFixtureTransport: VoiceTransport {
  var onEvent: ((VoiceEvent) -> Void)?
  var results: [VoiceToolOutput] = []
  var resultIDs: [String] = []
  func toolResult(callID: String, output: VoiceToolOutput) throws {
    results.append(output)
    resultIDs.append(callID)
  }
  var offers = 0
  var closed = false
  var muted = false
  var loudspeaker = false
  func offer() async throws -> String { offers += 1; return "v=0 fixture offer" }
  func accept(_ sdp: String) async throws {}
  func mute(_ muted: Bool) { self.muted = muted }
  func speaker(_ enabled: Bool) throws { loudspeaker = enabled }
  func close() { closed = true }
}

@MainActor final class VoiceFixtureTone: CallTone {
  var starts = 0
  var stops = 0
  func start() async { starts += 1 }
  func stop() async { stops += 1 }
}

@MainActor final class VoiceSessionTests: XCTestCase {
  private func api(available: Bool = true, failEnd: Bool = false) -> VoiceAPI {
    VoiceAPI { path, _, body in
      if path == "api/voice" { return try JSONEncoder().encode(VoiceAvailabilityFixture(available: available)) }
      if path.hasSuffix("/end") {
        if failEnd { throw VoiceError.connection }
        return Data("{\"ended\":true}".utf8)
      }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONEncoder().encode(AnswerFixture(
        operation: offer.operation, sdp: "v=0 fixture answer",
        expiresAt: (Date().timeIntervalSince1970 + 600) * 1000))
    }
  }
  private struct VoiceAvailabilityFixture: Encodable { let available: Bool }
  private struct AnswerFixture: Encodable {
    let operation: String
    let sdp: String
    let expiresAt: Double
  }

  func testUnavailableCallsDoNotOpenTheMicrophone() async {
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api(available: false), transport: transport, tone: VoiceFixtureTone())
    await call.start()
    XCTAssertEqual(call.phase, .failed)
    XCTAssertEqual(transport.offers, 0)
    XCTAssertTrue(transport.closed)
    XCTAssertEqual(call.error, VoiceError.unavailable.localizedDescription)
  }

  func testConnectedRequiresProviderStartedEventAndControlsAffectAudio() async {
    let transport = VoiceFixtureTransport()
    let tone = VoiceFixtureTone()
    let call = VoiceSession(api: api(), transport: transport, tone: tone)
    await call.start()
    XCTAssertEqual(call.phase, .connecting)
    transport.onEvent?(.connected)
    await Task.yield()
    XCTAssertEqual(call.phase, .connected)
    XCTAssertEqual(tone.starts, 1)
    XCTAssertEqual(tone.stops, 1)
    call.toggleMute()
    call.toggleSpeaker()
    XCTAssertTrue(transport.muted)
    XCTAssertTrue(transport.loudspeaker)
    await call.end()
    XCTAssertTrue(transport.closed)
    XCTAssertEqual(call.phase, .ended)
    transport.onEvent?(.connected)
    XCTAssertEqual(call.phase, .ended)
  }

  func testEndingStopsAudioEvenWhenServerHangupFails() async {
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api(failEnd: true), transport: transport, tone: VoiceFixtureTone())
    await call.start()
    transport.onEvent?(.connected)
    await call.end()
    XCTAssertTrue(transport.closed)
    XCTAssertEqual(call.phase, .failed)
    XCTAssertEqual(call.error, VoiceError.unconfirmed.localizedDescription)
  }

  func testCancelledAvailabilityCannotStartAudioLater() async {
    var resume: CheckedContinuation<Data, Error>?
    let api = VoiceAPI { _, _, _ in
      try await withCheckedThrowingContinuation { resume = $0 }
    }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    let starting = Task { await call.start() }
    await Task.yield()
    await call.end()
    resume?.resume(returning: Data("{\"available\":true}".utf8))
    await starting.value
    XCTAssertEqual(call.phase, .ended)
    XCTAssertEqual(transport.offers, 0)
    XCTAssertTrue(transport.closed)
  }

  func testCancellingNativePermissionCannotReopenTheMicrophone() async {
    var resume: CheckedContinuation<Bool, Never>?
    let transport = NativeVoiceTransport(permission: {
      await withCheckedContinuation { resume = $0 }
    })
    let starting = Task { try await transport.offer() }
    await Task.yield()
    transport.close()
    resume?.resume(returning: true)
    do { _ = try await starting.value; XCTFail("Cancelled permission started audio") } catch {
      XCTAssertTrue(error is CancellationError)
    }
  }

  func testVoiceCleanupRetainsOriginalCredentialsWithoutClearingTheNextAccount() async throws {
    let base = try XCTUnwrap(URL(string: "https://voice-\(UUID().uuidString).example.test"))
    try SessionKeychain.save("fixture-old-token", account: base.absoluteString)
    defer { try? SessionKeychain.save(nil, account: base.absoluteString) }
    let session = AuthSession(serviceURL: base, transport: { request in
      let body: String
      var status = 200
      switch request.url?.path {
      case "/auth/session": body = "{\"user\":{\"id\":\"old\",\"email\":\"fixture@example.test\"}}"
      case "/api/businesses": body = "[{\"id\":\"old-business\",\"name\":\"Fixture\"}]"
      case "/api/voice":
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-old-token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Business-Id"), "old-business")
        status = 401
        body = "{\"error\":\"Session expired\"}"
      default: body = "{}"
      }
      let response = try XCTUnwrap(HTTPURLResponse(url: base, statusCode: status, httpVersion: nil, headerFields: nil))
      return (Data(body.utf8), response)
    })
    await session.restore()
    let voice = session.voiceAPI()
    await session.signOut()
    session.user = AuthUser(id: "next-user", email: "next@example.test")
    session.businessID = "next-business"
    do { _ = try await voice.available(); XCTFail("Expired voice credentials were accepted") } catch {}
    XCTAssertEqual(session.user?.id, "next-user")
    XCTAssertEqual(session.businessID, "next-business")
  }
}
