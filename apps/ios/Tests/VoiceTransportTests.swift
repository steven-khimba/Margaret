import XCTest
import WebRTC
@testable import Margaret

@MainActor final class VoiceTransportTests: XCTestCase {
  func testFullProviderStartupEnablesWelcomeAndBothAudioControls() async throws {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(
      forResource: "voice-session-started", withExtension: "json"))
    let data = try Data(contentsOf: url)
    XCTAssertGreaterThan(data.count, 16_384)
    let transport = NativeVoiceTransport(permission: { true })
    let factory = RTCPeerConnectionFactory()
    let configuration = RTCConfiguration()
    let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    let peer = try XCTUnwrap(factory.peerConnection(
      with: configuration, constraints: constraints, delegate: nil))
    defer { peer.close(); transport.close() }
    let channel = try XCTUnwrap(peer.dataChannel(
      forLabel: "startup-fixture", configuration: RTCDataChannelConfiguration()))
    let fixture = VoiceFixtureTransport()
    let api = VoiceAPI { path, _, body in
      if path == "api/voice" { return Data("{\"available\":true}".utf8) }
      if path.hasSuffix("/end") { return Data("{\"ended\":true}".utf8) }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONEncoder().encode(StartupAnswer(
        operation: offer.operation, sdp: "v=0 fixture answer",
        expiresAt: (Date().timeIntervalSince1970 + 600) * 1000,
        welcome: "Hey, how’s your morning going?"))
    }
    let call = VoiceSession(api: api, transport: fixture, tone: VoiceFixtureTone())
    await call.start()
    transport.onEvent = fixture.onEvent
    transport.dataChannel(channel, didReceiveMessageWith: RTCDataBuffer(data: data, isBinary: false))
    for _ in 0..<20 { await Task.yield() }
    XCTAssertEqual(call.phase, .connected)
    XCTAssertEqual(fixture.welcomes, ["Hey, how’s your morning going?"])
    call.toggleMute()
    call.toggleSpeaker()
    XCTAssertTrue(fixture.muted)
    XCTAssertTrue(fixture.loudspeaker)
    call.toggleMute()
    call.toggleSpeaker()
    XCTAssertFalse(fixture.muted)
    XCTAssertFalse(fixture.loudspeaker)
    await call.end()
  }

  func testStartupBoundDoesNotRelaxToolTranscriptOrBinaryMessageLimits() throws {
    let padding = String(repeating: "x", count: 20_000)
    for type in ["response.event", "session.input_transcript.delta", "unknown"] {
      let data = Data("{\"type\":\"\(type)\",\"unused\":\"\(padding)\"}".utf8)
      XCTAssertNil(VoiceWireEvent.decode(data))
    }
    let startup = Data("{\"type\":\"session.started\",\"unused\":\"\(padding)\"}".utf8)
    XCTAssertEqual(VoiceWireEvent.decode(startup)?.type, "session.started")
    XCTAssertNil(VoiceWireEvent.decode(startup, isBinary: true))
    XCTAssertNil(VoiceWireEvent.decode(Data("{\"type\":\"session.started\",".utf8)))
    let oversized = String(repeating: "x", count: 524_288)
    XCTAssertNil(VoiceWireEvent.decode(Data("{\"type\":\"session.started\",\"unused\":\"\(oversized)\"}".utf8)))
  }

  private struct StartupAnswer: Encodable {
    let operation: String
    let sdp: String
    let expiresAt: Double
    let welcome: String
  }

  func testMuteSelectedBeforePermissionAppliesToTheFirstMicrophoneTrack() async throws {
    var permission: CheckedContinuation<Bool, Never>?
    let transport = NativeVoiceTransport(permission: {
      await withCheckedContinuation { permission = $0 }
    })
    let starting = Task { try await transport.offer() }
    await Task.yield()
    transport.mute(true)
    try transport.speaker(true)
    XCTAssertTrue(RTCAudioSessionConfiguration.webRTC().categoryOptions.contains(.defaultToSpeaker))
    permission?.resume(returning: true)
    _ = try await starting.value
    XCTAssertEqual(transport.microphone?.isEnabled, false)
    transport.mute(false)
    XCTAssertEqual(transport.microphone?.isEnabled, true)
    let clock = ContinuousClock()
    let began = clock.now
    transport.close()
    XCTAssertLessThan(began.duration(to: clock.now), .milliseconds(500))
    XCTAssertNil(transport.microphone)
    await transport.finishClosing()
    try transport.speaker(false)
  }

  func testNativeOfferUsesAudioOnlyAndCompletesAcrossTheSDKCallback() async throws {
    let transport = NativeVoiceTransport(permission: { true })
    defer { transport.close() }
    let offer = try await transport.offer()
    XCTAssertTrue(offer.hasPrefix("v=0"))
    XCTAssertTrue(offer.contains("m=audio"))
    XCTAssertFalse(offer.contains("m=video"))
  }
}
