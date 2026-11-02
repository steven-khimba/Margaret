import WebRTC
import XCTest

@testable import Margaret

@MainActor final class VoiceEndingTests: XCTestCase {
  func testOnlyCompleteValidEndCallToolCanHangUp() throws {
    func event(type: String = "response.output_item.done", arguments: String = "{}") throws
      -> VoiceWireEvent? {
      let data = try JSONSerialization.data(withJSONObject: [
        "type": "response.event",
        "event": [
          "type": type,
          "item": [
            "type": "function_call", "name": "end_call", "call_id": "goodbye",
            "arguments": arguments
          ]
        ]
      ])
      return VoiceWireEvent.decode(data)
    }
    XCTAssertEqual(try event()?.endCallID, "goodbye")
    XCTAssertNil(try event(type: "response.function_call_arguments.done")?.endCallID)
    XCTAssertNil(try event(arguments: #"{"reason":"quoted goodbye"}"#)?.endCallID)
    XCTAssertNil(try event(arguments: "null")?.endCallID)
    XCTAssertNil(
      VoiceWireEvent.decode(
        Data(#"{"type":"session.input_transcript.delta","delta":"goodbye"}"#.utf8))?.endCallID)
  }
  func testAssistantHangupEndsProviderOnceStopsAudioAndRecordsReason() async throws {
    var ends = 0
    let api = VoiceAPI { path, _, body in
      if path == "api/voice" { return Data(#"{"available":true}"#.utf8) }
      if path.hasSuffix("/end") {
        ends += 1
        return Data(#"{"ended":true}"#.utf8)
      }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      XCTAssertTrue(offer.endCall)
      return try JSONSerialization.data(withJSONObject: [
        "operation": offer.operation, "sdp": "v=0 fixture answer",
        "expiresAt": (Date().timeIntervalSince1970 + 600) * 1000
      ])
    }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    await call.start()
    transport.onEvent?(.connected)
    for _ in 0..<10 { await Task.yield() }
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
      peer.dataChannel(
        forLabel: "ending-fixture", configuration: RTCDataChannelConfiguration()))
    native.onEvent = transport.onEvent
    let goodbye = Data(
      (#"{"type":"response.event","event":{"type":"response.output_item.done","item":{"type":"function_call","#
        + #""name":"end_call","call_id":"bye","arguments":"{}"}}}"#)
        .utf8)
    native.dataChannel(
      channel, didReceiveMessageWith: RTCDataBuffer(data: goodbye, isBinary: false))
    for _ in 0..<20 { await Task.yield() }
    XCTAssertTrue(transport.closed)
    XCTAssertFalse(call.canChangeAudio)
    XCTAssertTrue(call.endedByMargaret)
    XCTAssertEqual(call.phase, .ended)
    transport.onEvent?(.endCall("bye"))
    await call.end()
    XCTAssertEqual(ends, 1)
  }
}
