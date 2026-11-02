import AVFAudio
import Foundation
import WebRTC

enum VoiceEvent: Sendable {
  case connected, closed, failed
  case job(VoiceJobProposal)
  case address(VoiceAddressLookup)
  case weather(VoiceWeatherCall)
  case eircodeCheck(VoiceEircodeCheck)
  case inputFragment(VoiceInputFragment)
  case captureBoundary(VoiceCaptureBoundary)
  case capture(VoiceCaptureCall)
}

@MainActor protocol VoiceTransport: AnyObject {
  var onEvent: ((VoiceEvent) -> Void)? { get set }
  func offer() async throws -> String
  func welcome(_ instruction: String) throws
  func accept(_ sdp: String) async throws
  func mute(_ muted: Bool)
  func speaker(_ enabled: Bool) throws
  func close()
  func toolResult(callID: String, output: VoiceToolOutput) throws
  func captureMode(_ kind: CodeKind?, captureID: String) throws -> String
  func confirmedReadback(kind: CodeKind, value: String) throws
}

@MainActor final class NativeVoiceTransport: NSObject, VoiceTransport {
  var onEvent: ((VoiceEvent) -> Void)?
  private let factory = RTCPeerConnectionFactory()
  private var peer: RTCPeerConnection?
  private var channel: RTCDataChannel?
  private var microphone: RTCAudioTrack?
  private var generation = 0
  private let permission: @MainActor () async -> Bool

  init(
    permission: @escaping @MainActor () async -> Bool = {
      AVAudioApplication.shared.recordPermission == .granted
    }
  ) {
    self.permission = permission
    super.init()
  }

  func offer() async throws -> String {
    let startedGeneration = generation
    let allowed = await permission()
    guard allowed else { throw VoiceError.microphone }
    try Task.checkCancellation()
    guard generation == startedGeneration else { throw CancellationError() }
    let configuration = RTCConfiguration()
    configuration.sdpSemantics = .unifiedPlan
    let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    guard
      let connection = factory.peerConnection(
        with: configuration, constraints: constraints, delegate: self
      )
    else { throw VoiceError.connection }
    peer = connection
    let track = factory.audioTrack(withTrackId: "margaret-microphone")
    microphone = track
    connection.add(track, streamIds: ["margaret-call"])
    channel = connection.dataChannel(
      forLabel: "oai-events", configuration: RTCDataChannelConfiguration())
    channel?.delegate = self
    let offer: String = try await withCheckedThrowingContinuation { continuation in
      connection.offer(for: constraints) { description, error in
        if let error {
          continuation.resume(throwing: error)
        } else if let description {
          continuation.resume(returning: description.sdp)
        } else {
          continuation.resume(throwing: VoiceError.connection)
        }
      }
    }
    try await setDescription(RTCSessionDescription(type: .offer, sdp: offer), local: true)
    return try await gatheredOffer()
  }

  private func gatheredOffer() async throws -> String {
    for _ in 0..<100 {
      try Task.checkCancellation()
      guard let peer else { throw CancellationError() }
      if peer.iceGatheringState == .complete, let sdp = peer.localDescription?.sdp { return sdp }
      try await Task.sleep(for: .milliseconds(100))
    }
    throw VoiceError.connection
  }

  func accept(_ sdp: String) async throws {
    // WebRTC owns call-audio activation when media starts and balances it on
    // peer close. A separate application lease would activate input too early.
    try await setDescription(RTCSessionDescription(type: .answer, sdp: sdp), local: false)
  }

  private func setDescription(_ description: RTCSessionDescription, local: Bool) async throws {
    guard let peer else { throw CancellationError() }
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      let completion: @Sendable (Error?) -> Void = { error in
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
      }
      if local {
        peer.setLocalDescription(description, completionHandler: completion)
      } else {
        peer.setRemoteDescription(description, completionHandler: completion)
      }
    }
  }

  func mute(_ muted: Bool) { microphone?.isEnabled = !muted }
  func speaker(_ enabled: Bool) throws {
    let audio = RTCAudioSession.sharedInstance()
    audio.lockForConfiguration()
    defer { audio.unlockForConfiguration() }
    try audio.overrideOutputAudioPort(enabled ? .speaker : .none)
  }
  func toolResult(callID: String, output: VoiceToolOutput) throws {
    let encoder = JSONEncoder()
    let result = try encoder.encode(output)
    guard let text = String(data: result, encoding: .utf8), let channel else {
      throw VoiceError.connection
    }
    let message = VoiceToolResult(item: .init(callID: callID, output: text))
    guard channel.sendData(RTCDataBuffer(data: try encoder.encode(message), isBinary: false)),
      channel.sendData(
        RTCDataBuffer(data: Data("{\"type\":\"response.create\"}".utf8), isBinary: false))
    else { throw VoiceError.connection }
  }
  func sendCaptureEvent(_ data: Data, resume: Bool = false) throws {
    guard let channel, channel.sendData(RTCDataBuffer(data: data, isBinary: false)) else {
      throw VoiceError.connection
    }
    if resume && !channel.sendData(
      RTCDataBuffer(data: Data("{\"type\":\"response.create\"}".utf8), isBinary: false)) {
      throw VoiceError.connection
    }
  }
  func close() {
    generation += 1
    microphone?.isEnabled = false
    channel?.delegate = nil
    channel?.close()
    channel = nil
    peer?.delegate = nil
    peer?.close()
    peer = nil
    microphone = nil
  }
}

extension NativeVoiceTransport: RTCPeerConnectionDelegate, RTCDataChannelDelegate {
  nonisolated func peerConnection(
    _ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream
  ) {}
  nonisolated func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
  nonisolated func peerConnection(
    _ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState
  ) {
    if newState == .failed || newState == .disconnected {
      Task { @MainActor [weak self] in self?.onEvent?(.failed) }
    }
  }
  nonisolated func peerConnection(
    _ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel
  ) {}
  nonisolated func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
    if dataChannel.readyState == .closed {
      Task { @MainActor [weak self] in self?.onEvent?(.closed) }
    }
  }
  nonisolated func dataChannel(
    _ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer
  ) {
    guard !buffer.isBinary, buffer.data.count <= 16_384,
      let event = try? JSONDecoder().decode(VoiceWireEvent.self, from: buffer.data)
    else { return }
    let value: VoiceEvent?
    switch event.type {
    case "session.started": value = .connected
    case "session.closed": value = .closed
    case "error": value = .failed
    default:
      let business: VoiceEvent? =
        event.proposal.map { .job($0) } ?? event.addressLookup.map { .address($0) }
        ?? event.weatherCall.map { .weather($0) } ?? event.eircodeCheck.map { .eircodeCheck($0) }
      let capture: VoiceEvent? = event.captureCall.map { .capture($0) }
        ?? event.inputFragment.map { .inputFragment($0) }
        ?? event.captureBoundary.map { .captureBoundary($0) }
      value = business ?? capture
    }
    if let value { Task { @MainActor [weak self] in self?.onEvent?(value) } }
  }
}
