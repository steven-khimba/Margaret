import XCTest
@testable import Margaret

@MainActor final class VoiceFixtureTransport: VoiceTransport {
  var onEvent: ((VoiceEvent) -> Void)?
  var results: [VoiceToolOutput] = []
  var resultIDs: [String] = []
  func toolResult(callID: String, output: VoiceToolOutput) throws {
    if failCapture { throw VoiceError.connection }
    results.append(output)
    resultIDs.append(callID)
  }
  struct CaptureCommand {
    let kind: CodeKind?
    let captureID: String
    let commandID: String
  }
  var captureCommands: [CaptureCommand] = []
  var confirmations: [(CodeKind, String)] = []
  var failCapture = false
  func captureMode(_ kind: CodeKind?, captureID: String) throws -> String {
    if failCapture { throw VoiceError.connection }
    let command = UUID().uuidString
    captureCommands.append(CaptureCommand(kind: kind, captureID: captureID, commandID: command))
    return command
  }
  func confirmedReadback(kind: CodeKind, value: String) throws {
    if failCapture { throw VoiceError.connection }
    confirmations.append((kind, value))
  }
  var layoutOutcomes: [String] = []
  func layoutOutcome(_ status: String) throws { layoutOutcomes.append(status) }
  var attachmentContexts: [CallAttachmentDiscussion] = []
  func attachmentContext(_ context: CallAttachmentDiscussion) throws {
    if failCapture || closed { throw VoiceError.connection }
    attachmentContexts.append(context)
  }
  var welcomes: [String] = []
  func welcome(_ instruction: String) throws { welcomes.append(instruction) }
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
  var stopping: (() async -> Void)?
  func start() async { starts += 1 }
  func stop() async { stops += 1; await stopping?() }
}

@MainActor final class VoiceSessionTests: XCTestCase {
  private func api(available: Bool = true, failEnd: Bool = false, welcome: String? = nil) -> VoiceAPI {
    VoiceAPI { path, _, body in
      if path == "api/voice" { return try JSONEncoder().encode(VoiceAvailabilityFixture(available: available)) }
      if path.hasSuffix("/end") {
        if failEnd { throw VoiceError.connection }
        return Data("{\"ended\":true}".utf8)
      }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONEncoder().encode(AnswerFixture(
        operation: offer.operation, sdp: "v=0 fixture answer",
        expiresAt: (Date().timeIntervalSince1970 + 600) * 1000, welcome: welcome))
    }
  }
  private struct VoiceAvailabilityFixture: Encodable { let available: Bool }
  private struct AnswerFixture: Encodable {
    let operation: String
    let sdp: String
    let expiresAt: Double
    var welcome: String?
  }

  nonisolated private static func fixtureAnswer(_ body: (any Encodable)?) throws -> Data {
    let offer = try XCTUnwrap(body as? VoiceOffer)
    return try JSONEncoder().encode(AnswerFixture(
      operation: offer.operation, sdp: "v=0 fixture answer",
      expiresAt: (Date().timeIntervalSince1970 + 600) * 1000))
  }

  func testControlsCanBeSelectedBeforeAvailabilityAndSurviveConnection() async {
    var available: CheckedContinuation<Data, Error>?
    let api = VoiceAPI { path, _, body in
      if path == "api/voice" {
        return try await withCheckedThrowingContinuation { available = $0 }
      }
      if path.hasSuffix("/end") { return Data("{\"ended\":true}".utf8) }
      return try Self.fixtureAnswer(body)
    }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    let starting = Task { await call.start() }
    for _ in 0..<100 where available == nil { await Task.yield() }
    XCTAssertNotNil(available)
    XCTAssertEqual(transport.offers, 0)
    XCTAssertTrue(call.canChangeAudio)
    call.toggleMute()
    call.toggleSpeaker()
    XCTAssertTrue(call.muted)
    XCTAssertTrue(call.speaker)
    available?.resume(returning: Data("{\"available\":true}".utf8))
    await starting.value
    XCTAssertEqual(call.phase, .connecting)
    transport.onEvent?(.connected)
    for _ in 0..<10 { await Task.yield() }
    XCTAssertTrue(transport.muted)
    XCTAssertTrue(transport.loudspeaker)
    XCTAssertEqual(call.phase, .connected)
    await call.end()
    call.toggleMute()
    call.toggleSpeaker()
    XCTAssertTrue(call.muted)
    XCTAssertTrue(call.speaker)
    XCTAssertFalse(call.canChangeAudio)
  }

  func testHangupDoesNotWaitForAudioOrServerAndRetainsOneCleanup() async {
    var serverEnd: CheckedContinuation<Data, Error>?
    var stoppedTone: CheckedContinuation<Void, Never>?
    var ends = 0
    let api = VoiceAPI { path, _, body in
      if path.hasSuffix("/end") {
        ends += 1
        return try await withCheckedThrowingContinuation { serverEnd = $0 }
      }
      if path == "api/voice" { return Data("{\"available\":true}".utf8) }
      return try Self.fixtureAnswer(body)
    }
    let tone = VoiceFixtureTone()
    tone.stopping = { await withCheckedContinuation { stoppedTone = $0 } }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: tone)
    // Keep availability pending so ringback teardown is still required at hangup.
    var availability: CheckedContinuation<Data, Error>?
    let waitingAPI = VoiceAPI { path, _, _ in
      if path == "api/voice" {
        return try await withCheckedThrowingContinuation { availability = $0 }
      }
      throw VoiceError.connection
    }
    let ringing = VoiceSession(api: waitingAPI, transport: VoiceFixtureTransport(), tone: tone)
    let starting = Task { await ringing.start() }
    for _ in 0..<100 where availability == nil { await Task.yield() }
    let clock = ContinuousClock()
    let began = clock.now
    ringing.hangUp()
    XCTAssertLessThan(began.duration(to: clock.now), .milliseconds(500))
    XCTAssertEqual(ringing.phase, .ended)
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(tone.stops, 1)
    XCTAssertNotNil(stoppedTone)
    stoppedTone?.resume()
    availability?.resume(returning: Data("{\"available\":true}".utf8))
    await starting.value
    tone.stopping = nil
    await call.start()
    call.hangUp()
    call.hangUp()
    XCTAssertTrue(transport.closed)
    XCTAssertNil(transport.onEvent)
    XCTAssertEqual(call.phase, .ended)
    for _ in 0..<20 { await Task.yield() }
    XCTAssertEqual(ends, 1)
    XCTAssertNotNil(serverEnd)
    // A late failed acknowledgement remains recorded without reopening the call.
    serverEnd?.resume(throwing: VoiceError.connection)
    await call.end()
    XCTAssertEqual(call.error, VoiceError.unconfirmed.localizedDescription)
    XCTAssertEqual(ends, 1)
  }

  func testWelcomeIsSentOnceOnlyAfterProviderStartedAndDoesNotReplayWhenControlsChange() async {
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api(welcome: "Hey, how’s your morning going?"),
      transport: transport, tone: VoiceFixtureTone())
    await call.start()
    XCTAssertTrue(transport.welcomes.isEmpty)
    for _ in 0..<3 { transport.onEvent?(.connected) }
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(transport.welcomes, ["Hey, how’s your morning going?"])
    call.toggleMute()
    call.toggleSpeaker()
    XCTAssertEqual(transport.welcomes.count, 1)
    await call.end()
    transport.onEvent?(.connected)
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(transport.welcomes.count, 1)
  }
  func testEndBeforeQueuedConnectionSuppressesWelcomeAndOversizedServerTextIsRejected() async {
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api(welcome: "Warm welcome"), transport: transport, tone: VoiceFixtureTone())
    await call.start()
    transport.onEvent?(.connected)
    await call.end()
    for _ in 0..<10 { await Task.yield() }
    XCTAssertTrue(transport.welcomes.isEmpty)
    let rejectedTransport = VoiceFixtureTransport()
    let rejected = VoiceSession(api: api(welcome: String(repeating: "x", count: 1025)),
      transport: rejectedTransport, tone: VoiceFixtureTone())
    await rejected.start()
    XCTAssertEqual(rejected.phase, .failed)
    XCTAssertTrue(rejectedTransport.welcomes.isEmpty)
    XCTAssertTrue(rejectedTransport.closed)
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
    for _ in 0..<100 where resume == nil { await Task.yield() }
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
