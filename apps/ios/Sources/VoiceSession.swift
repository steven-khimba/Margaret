import Foundation
import Observation

@MainActor @Observable final class VoiceSession {
  enum Phase { case connecting, connected, ending, ended, failed }
  private(set) var phase: Phase = .connecting
  private(set) var muted = false
  private(set) var speaker = false
  private(set) var error: String?
  private(set) var needsMicrophone = false
  let jobs: VoiceJobCoordinator
  let eircode: CallEircodeState
  let codes: VoiceCaptureCoordinator
  private let addresses: VoiceAddressCoordinator
  private let forecasts: VoiceWeatherCoordinator
  private let eircodes: VoiceEircodeCoordinator
  var pendingJob: VoiceJobProposal? { jobs.proposal }
  var savingJob: Bool { jobs.saving }
  var jobError: String? { jobs.error }
  func saveJob() async { await jobs.save() }
  func cancelJob() { jobs.cancel() }
  private let api: VoiceAPI
  private let transport: any VoiceTransport
  private let tone: any CallTone
  private let operation = UUID().uuidString.lowercased()
  private var submitted = false
  private var started = false
  private var cancelled = false
  private var ringing = false
  private var welcome: String?
  private var welcomed = false
  private var deadline: Task<Void, Never>?

  init(
    api: VoiceAPI, transport: any VoiceTransport = NativeVoiceTransport(),
    tone: any CallTone = NativeCallTone(), addressLookup: EircodeLookup = EircodeLookup(),
    weatherLookup: WeatherLookup? = nil
  ) {
    let display = CallEircodeState()
    eircode = display
    codes = VoiceCaptureCoordinator(transport: transport, display: display)
    jobs = VoiceJobCoordinator(api: api, transport: transport)
    eircodes = VoiceEircodeCoordinator(transport: transport, display: display)
    addresses = VoiceAddressCoordinator(
      transport: transport, resolver: addressLookup, display: display)
    forecasts = VoiceWeatherCoordinator(
      transport: transport,
      lookup: weatherLookup ?? WeatherLookup(fetch: { try await api.weather($0) }))
    self.api = api
    self.transport = transport
    self.tone = tone
    transport.onEvent = { [weak self] event in self?.receive(event) }
  }
  func start() async {
    guard !started else { return }
    started = true
    ringing = true
    await tone.start()
    do {
      try checkActive()
      guard try await api.available() else { throw VoiceError.unavailable }
      try checkActive()
      let offer = try await transport.offer()
      try checkActive()
      submitted = true
      let answer = try await api.connect(operation: operation, sdp: offer)
      guard answer.operation == operation else { throw VoiceError.connection }
      try checkActive()
      await stopRinging()
      try checkActive()
      welcome = answer.welcome
      try await transport.accept(answer.sdp)
      try checkActive()
      let remaining = min(600, max(0, answer.expiresAt / 1000 - Date().timeIntervalSince1970))
      deadline = Task { [weak self] in
        do {
          try await Task.sleep(for: .seconds(min(remaining, 30)))
          guard let self else { return }
          if self.phase == .connecting {
            self.error = VoiceError.connection.localizedDescription
            self.deadline = nil
            await self.end()
          } else {
            try await Task.sleep(for: .seconds(max(0, remaining - 30)))
            self.deadline = nil
            await self.end()
          }
        } catch {}
      }
    } catch is CancellationError {
      await end()
    } catch {
      if cancelled { return }
      if let failure = error as? VoiceError, case .microphone = failure { needsMicrophone = true }
      self.error = error.localizedDescription
      await end(failed: true)
    }
  }
  private func checkActive() throws {
    try Task.checkCancellation()
    if cancelled { throw CancellationError() }
  }
  private func receive(_ event: VoiceEvent) {
    guard !cancelled else { return }
    switch event {
    case .capture, .inputFragment, .captureBoundary: receiveCapture(event)
    case .job(let proposal): jobs.receive(proposal)
    case .address(let lookup): addresses.receive(lookup)
    case .weather(let call): forecasts.receive(call)
    case .eircodeCheck(let call): eircodes.receive(call)
    case .connected: connected()
    case .closed: remoteClosed()
    case .failed:
      error = VoiceError.connection.localizedDescription
      Task { await end(failed: true) }
    }
  }
  private func connected() {
    Task {
      await stopRinging()
      guard !cancelled else { return }
      phase = .connected
      guard !welcomed, let welcome else { return }
      welcomed = true
      do { try transport.welcome(welcome) } catch {
        self.error = VoiceError.connection.localizedDescription
        await end(failed: true)
      }
    }
  }
  private func receiveCapture(_ event: VoiceEvent) {
    switch event {
    case .capture(let call): codes.receive(call)
    case .inputFragment(let fragment): codes.receive(fragment)
    case .captureBoundary(let boundary): codes.receive(boundary)
    default: break
    }
  }
  private func remoteClosed() {
    cancelled = true
    welcome = nil
    addresses.close()
    forecasts.close()
    eircodes.close()
    codes.close()
    transport.close()
    deadline?.cancel()
    phase = .ended
    Task {
      await stopRinging()
      await finishRemote()
    }
  }
  func end(failed: Bool = false) async {
    guard phase != .ending && phase != .ended && phase != .failed else { return }
    cancelled = true
    phase = .ending
    welcome = nil
    addresses.close()
    forecasts.close()
    eircodes.close()
    codes.close()
    deadline?.cancel()
    transport.close()
    await stopRinging()
    await finishRemote()
    phase = failed || error != nil ? .failed : .ended
  }
  private func stopRinging() async {
    guard ringing else { return }
    ringing = false
    await tone.stop()
  }
  private func finishRemote() async {
    guard submitted else { return }
    do {
      if try await !api.end(operation: operation) {
        error = VoiceError.unconfirmed.localizedDescription
      }
    } catch { self.error = VoiceError.unconfirmed.localizedDescription }
  }
  func toggleMute() {
    guard phase == .connected else { return }
    muted.toggle()
    transport.mute(muted)
  }
  func toggleSpeaker() {
    guard phase == .connected else { return }
    do {
      try transport.speaker(!speaker)
      speaker.toggle()
    } catch { self.error = "The audio output couldn’t change. Check your connected headphones." }
  }
}
