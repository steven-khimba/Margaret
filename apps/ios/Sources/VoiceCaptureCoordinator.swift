import Foundation
import Observation

/// Read-only, call-local capture. No customer identity, database writes or commercial authority.
@MainActor @Observable final class VoiceCaptureCoordinator {
  struct Capture {
    let id: String
    let kind: CodeKind
    let customer: String
    var raw = ""
    var ready = false
    var boundary: Int?
  }
  struct Readback: Identifiable {
    let id: String
    let captureID: String
    let kind: CodeKind
    let customer: String
    let value: String
    let toolID: String?
    let requiresConfirmation: Bool
    var confirmed = false
    var needsConfirmation: Bool { !confirmed && requiresConfirmation }
  }
  private(set) var capture: Capture?
  private(set) var readback: Readback?
  private(set) var notice: String?
  var awaitingConfirmation: Bool { readback?.needsConfirmation == true }
  private let transport: any VoiceTransport
  private let display: CallEircodeState
  private let readinessTimeout: Duration
  private var manualSelection = false
  private var commandID: String?
  private var deadline: Task<Void, Never>?
  private var seen: Set<String> = []
  private var fragments: Set<String> = []
  private var switches = 0
  private var closed = false

  init(transport: any VoiceTransport, display: CallEircodeState, readinessTimeout: Duration = .seconds(5)) {
    self.readinessTimeout = readinessTimeout
    self.transport = transport
    self.display = display
  }
  func receive(_ call: VoiceCaptureCall) {
    guard !closed, !seen.contains(call.id) else { return }
    guard seen.count < 100 else { fail(); return }
    seen.insert(call.id)
    guard !awaitingConfirmation else {
      reply(call.id, status: "busy_waiting_for_on_screen_confirmation")
      return
    }
    if !call.readback {
      begin(call)
      return
    }
    show(call)
  }
  private func begin(_ call: VoiceCaptureCall) {
    if !manualSelection || capture == nil {
      start(kind: call.request.kind, customer: call.request.customer)
    }
    reply(call.id, status: capture == nil ? "capture_unavailable" : "capture_started",
      captureID: capture?.id, kind: capture?.kind)
  }
  private func show(_ call: VoiceCaptureCall) {
    guard readback == nil else {
      reply(call.id, status: "readback_already_shown_start_new_capture")
      return
    }
    guard let capture, capture.id == call.request.captureID, capture.kind == call.request.kind
    else {
      reply(call.id, status: "stale_capture_start_again")
      return
    }
    guard let raw = call.request.value, let value = CodeValue.normalize(raw, kind: capture.kind)
    else {
      reply(call.id, status: "invalid_detail_ask_to_repeat_or_correct")
      return
    }
    let required = call.request.confirmationRequired == true
    readback = Readback(
      id: call.id, captureID: capture.id, kind: capture.kind,
      customer: capture.customer, value: value, toolID: required ? call.id : nil,
      requiresConfirmation: required)
    deadline?.cancel()
    notice = nil
    if !required {
      manualSelection = false
      reply(
        call.id, status: "readback_shown_unconfirmed", captureID: capture.id,
        kind: capture.kind, value: value)
    }
  }
  func receive(_ boundary: VoiceCaptureBoundary) {
    guard !closed, commandID == boundary.commandID, var capture, !capture.ready else { return }
    commandID = nil
    capture.boundary = boundary.endMs
    capture.ready = true
    self.capture = capture
    deadline?.cancel()
    notice = nil
  }
  func receive(_ fragment: VoiceInputFragment) {
    guard !closed, readback == nil, var capture, capture.ready, let boundary = capture.boundary,
      fragment.startMs >= boundary, !fragments.contains(fragment.id)
    else { return }
    guard fragments.count < 256 else { pause(); return }
    fragments.insert(fragment.id)
    let raw = capture.raw + fragment.text
    guard raw.count <= 500, raw.utf8.count <= 2000 else {
      pause()
      return
    }
    capture.raw = raw
    self.capture = capture
  }
  private func pause() {
    capture?.ready = false
    notice = "That was a long detail. Start again to keep the read-back clear."
  }
  func override(_ kind: CodeKind) {
    guard !closed else { return }
    cancelPending()
    start(kind: kind, customer: capture?.customer ?? "This call")
    manualSelection = true
  }
  func restart() {
    guard let capture else { return }
    override(capture.kind)
  }
  func stop() {
    guard !closed, capture != nil || readback != nil else { return }
    cancelPending()
    reset()
    display.clear()
    do { _ = try transport.captureMode(nil, captureID: UUID().uuidString.lowercased()) } catch {
      fail()
    }
  }
  func confirm(_ id: String) {
    guard !closed, var item = readback, item.id == id, item.needsConfirmation,
      capture?.id == item.captureID
    else { return }
    // Freeze and consume before sending: double taps cannot generate duplicate confirmation.
    item.confirmed = true
    manualSelection = false
    readback = item
    // Close the panel before resuming the tool, so later speech cannot refill it.
    reset()
    display.clear()
    do { _ = try transport.captureMode(nil, captureID: UUID().uuidString.lowercased()) } catch {
      fail()
      return
    }
    if let toolID = item.toolID {
      reply(
        toolID, status: "information_confirmed_on_screen", captureID: item.captureID,
        kind: item.kind, value: item.value)
    } else {
      do { try transport.confirmedReadback(kind: item.kind, value: item.value) } catch {
        fail()
      }
    }
  }
  func correct(_ id: String) {
    guard !closed, let item = readback, item.id == id else { return }
    override(item.kind)
  }
  func choosePreset(_ value: String) {
    guard !closed, !awaitingConfirmation, let capture, capture.kind.presets.contains(value) else {
      return
    }
    readback = Readback(
      id: UUID().uuidString, captureID: capture.id, kind: capture.kind,
      customer: capture.customer, value: value, toolID: nil, requiresConfirmation: true)
  }
  func close() {
    closed = true
    reset()
    seen.removeAll()
  }
  private func start(kind: CodeKind, customer: String) {
    guard !closed else { return }
    reset()
    guard switches < 30 else {
      notice = "Read-back limit reached. Continue aloud or enter details after the call."
      return
    }
    switches += 1
    display.clear()
    let id = UUID().uuidString.lowercased()
    capture = Capture(id: id, kind: kind, customer: customer)
    do {
      commandID = try transport.captureMode(kind, captureID: id)
      let timeout = readinessTimeout
      deadline = Task { [weak self] in
        do {
          try await Task.sleep(for: timeout)
          guard let self, self.capture?.id == id, self.capture?.ready == false else { return }
          self.notice =
            "Live text isn’t ready. Margaret can still show the complete detail for you to check."
        } catch {}
      }
    } catch { fail() }
  }
  private func cancelPending() {
    if let item = readback, item.needsConfirmation, let toolID = item.toolID {
      reply(
        toolID, status: "needs_correction", captureID: item.captureID, kind: item.kind,
        value: item.value)
    }
  }
  private func reset() {
    deadline?.cancel()
    deadline = nil
    commandID = nil
    capture = nil
    readback = nil
    notice = nil
    fragments.removeAll()
    manualSelection = false
  }
  private func fail() {
    close()
    transport.onEvent?(.failed)
  }
  private func reply(
    _ id: String, status: String, captureID: String? = nil, kind: CodeKind? = nil,
    value: String? = nil
  ) {
    guard !closed else { return }
    do {
      try transport.toolResult(
        callID: id,
        output: VoiceToolOutput(
          status: status,
          kind: kind, value: value, captureID: captureID))
    } catch { fail() }
  }
}
