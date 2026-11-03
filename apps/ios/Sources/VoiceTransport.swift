import AVFAudio
import Foundation
import OSLog
import WebRTC

enum VoiceEvent: Sendable {
  case connected, closed, failed
  case endCall(String)
  case draftRevision(VoiceDraftRevision)
  case pdfReview(VoicePDFReview)
  case endCapture(String)
  case schedule(VoiceScheduleCall)
  case job(VoiceJobProposal)
  case note(VoiceNoteCall)
  case commercial(VoiceCommercialCall)
  case address(VoiceAddressLookup)
  case weather(VoiceWeatherCall)
  case jobSearch(VoiceJobSearchCall)
  case eircodeCheck(VoiceEircodeCheck)
  case assistantFragment(VoiceInputFragment)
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
  func finishClosing() async
  func toolResult(callID: String, output: VoiceToolOutput) throws
  func captureMode(_ kind: CodeKind?, captureID: String) throws -> String
  func layoutOutcome(_ status: String) throws
  func attachmentContext(_ context: CallAttachmentDiscussion) throws
  func pdfVisible(_ key: String, askLayout: Bool, vatMinor: Int) throws
  func confirmedReadback(kind: CodeKind, value: String) throws
}

extension VoiceTransport {
  func attachmentContext(_ context: CallAttachmentDiscussion) throws { throw VoiceError.unavailable }
  func pdfVisible(_ key: String, askLayout: Bool, vatMinor: Int) throws { throw VoiceError.unavailable }
  func finishClosing() async {}
}

/// Sole owner of detached media after delegates and live references have been cleared.
/// WebRTC supports closing on a worker thread; Core Audio teardown can block for seconds.
private struct VoiceMediaCleanup: @unchecked Sendable {
  let peer: RTCPeerConnection?
  let channel: RTCDataChannel?
  func close() {
    channel?.close()
    peer?.close()
  }
}

@MainActor final class NativeVoiceTransport: NSObject, VoiceTransport {
  var onEvent: ((VoiceEvent) -> Void)?
  private let factory = RTCPeerConnectionFactory()
  private var peer: RTCPeerConnection?
  private var channel: RTCDataChannel?
  private(set) var microphone: RTCAudioTrack?
  private var muted = false
  private var loudspeaker = false
  private var closing: Task<Void, Never>?
  private var generation = 0
  private let requestedAt: ContinuousClock.Instant
  private var audioProbe: Task<Void, Never>?
  private let permission: @MainActor () async -> Bool

  init(
    requestedAt: ContinuousClock.Instant = .now,
    permission: @escaping @MainActor () async -> Bool = {
      AVAudioApplication.shared.recordPermission == .granted
    }
  ) {
    self.requestedAt = requestedAt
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
    track.isEnabled = !muted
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
    // The provider supplies remote ICE candidates. Local gathering and connectivity
    // checks can continue while the server creates the session.
    return offer
  }

  func accept(_ sdp: String) async throws {
    // WebRTC owns call-audio activation when media starts and balances it on
    // peer close. A separate application lease would activate input too early.
    configureSpeaker()
    try await setDescription(RTCSessionDescription(type: .answer, sdp: sdp), local: false)
    let mediaConnected = ContinuousClock.now
    audioProbe = Task { [weak self] in
      for _ in 0..<120 {
        guard !Task.isCancelled, let self, let peer else { return }
        let audible = await withCheckedContinuation { continuation in
          peer.statistics { report in
            let inbound = report.statistics.values.contains { stat in
              stat.type == "inbound-rtp" && (stat.values["kind"] as? String) == "audio"
                && ((stat.values["totalAudioEnergy"] as? NSNumber)?.doubleValue ?? 0) > 0
                && ((stat.values["jitterBufferEmittedCount"] as? NSNumber)?.intValue ?? 0) > 0
            }
            continuation.resume(returning: inbound)
          }
        }
        if audible, !Task.isCancelled {
          let elapsed = requestedAt.duration(to: .now).components
          let milliseconds = elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
          let media = mediaConnected.duration(to: .now).components
          let handoff = media.seconds * 1000 + media.attoseconds / 1_000_000_000_000_000
          let logger = Logger(subsystem: "ie.margaret.app", category: "CallTiming")
          logger.info("Tap to inbound speech: \(milliseconds) ms; negotiated media to speech: \(handoff) ms")
          return
        }
        do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
      }
    }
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

  func mute(_ muted: Bool) {
    self.muted = muted
    microphone?.isEnabled = !muted
  }
  private func configureSpeaker() {
    let configuration = RTCAudioSessionConfiguration.webRTC()
    if loudspeaker {
      configuration.categoryOptions.insert(.defaultToSpeaker)
    } else {
      configuration.categoryOptions.remove(.defaultToSpeaker)
    }
    RTCAudioSessionConfiguration.setWebRTC(configuration)
  }
  func speaker(_ enabled: Bool) throws {
    let previous = loudspeaker
    loudspeaker = enabled
    configureSpeaker()
    // Ringback uses playback, where a call-audio override is invalid. The stored
    // route is applied by WebRTC before incoming media activates call audio.
    let audio = RTCAudioSession.sharedInstance()
    guard audio.category == AVAudioSession.Category.playAndRecord.rawValue else { return }
    audio.lockForConfiguration()
    defer { audio.unlockForConfiguration() }
    do { try audio.overrideOutputAudioPort(enabled ? .speaker : .none) } catch {
      loudspeaker = previous
      configureSpeaker()
      throw error
    }
  }
  func toolResult(callID: String, output: VoiceToolOutput) throws {
    guard let channel else {
      throw VoiceError.connection
    }
    let message = try VoiceToolResult.encoded(callID: callID, output: output)
    guard channel.sendData(RTCDataBuffer(data: message, isBinary: false)),
      channel.sendData(
        RTCDataBuffer(data: Data("{\"type\":\"response.create\"}".utf8), isBinary: false))
    else { throw VoiceError.connection }
  }
  func sendCaptureEvent(_ data: Data, resume: Bool = false) throws {
    guard let channel, channel.sendData(RTCDataBuffer(data: data, isBinary: false)) else {
      throw VoiceError.connection
    }
    if resume
      && !channel.sendData(
        RTCDataBuffer(data: Data("{\"type\":\"response.create\"}".utf8), isBinary: false)) {
      throw VoiceError.connection
    }
  }
  func close() {
    audioProbe?.cancel()
    audioProbe = nil
    generation += 1
    microphone?.isEnabled = false
    channel?.delegate = nil
    peer?.delegate = nil
    let media = VoiceMediaCleanup(peer: peer, channel: channel)
    channel = nil
    peer = nil
    microphone = nil
    let previous = closing
    closing = Task.detached {
      await previous?.value
      media.close()
    }
  }
  func finishClosing() async { await closing?.value }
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
    guard let event = VoiceWireEvent.decode(buffer.data, isBinary: buffer.isBinary)
    else { return }
    let value = event.action
    if let value { Task { @MainActor [weak self] in self?.onEvent?(value) } }
  }
}

extension VoiceWireEvent {
  var action: VoiceEvent? {
    switch type {
    case "session.started": return .connected
    case "session.closed": return .closed
    case "error": return .failed
    default:
      return endCallID.map { .endCall($0) } ?? endCaptureID.map { .endCapture($0) }
        ?? reviewEvent ?? lookupEvent ?? captureEvent
    }
  }
  private var reviewEvent: VoiceEvent? {
    if let draftRevision { return .draftRevision(draftRevision) }
    if let pdfReview { return .pdfReview(pdfReview) }
    return proposal.map { .job($0) } ?? scheduleCall.map { .schedule($0) }
      ?? noteCall.map { .note($0) } ?? commercialCall.map { .commercial($0) }
  }
  private var lookupEvent: VoiceEvent? {
    addressLookup.map { .address($0) } ?? weatherCall.map { .weather($0) }
      ?? eircodeCheck.map { .eircodeCheck($0) } ?? jobSearchCall.map { .jobSearch($0) }
  }
  private var captureEvent: VoiceEvent? {
    assistantFragment.map { .assistantFragment($0) } ?? captureCall.map { .capture($0) }
      ?? inputFragment.map { .inputFragment($0) }
      ?? captureBoundary.map { .captureBoundary($0) }
  }
}
