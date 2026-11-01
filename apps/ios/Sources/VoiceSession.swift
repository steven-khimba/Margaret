import Foundation
import Observation

@MainActor @Observable final class VoiceSession {
  enum Phase { case connecting, connected, ending, ended, failed }
  private(set) var phase: Phase = .connecting
  private(set) var muted = false
  private(set) var speaker = false
  private(set) var error: String?
  let jobs: VoiceJobCoordinator
  var pendingJob: VoiceJobProposal? { jobs.proposal }
  var savingJob: Bool { jobs.saving }
  var jobError: String? { jobs.error }
  func saveJob() async { await jobs.save() }
  func cancelJob() { jobs.cancel() }
  private let api: VoiceAPI
  private let transport: any VoiceTransport
  private let operation = UUID().uuidString.lowercased()
  private var submitted = false
  private var started = false
  private var cancelled = false
  private var deadline: Task<Void, Never>?

  init(api: VoiceAPI, transport: any VoiceTransport = NativeVoiceTransport()) {
    jobs = VoiceJobCoordinator(api: api, transport: transport)
    self.api = api
    self.transport = transport
    transport.onEvent = { [weak self] event in self?.receive(event) }
  }
  func start() async {
    guard !started else { return }
    started = true
    do {
      guard try await api.available() else { throw VoiceError.unavailable }
      try checkActive()
      let offer = try await transport.offer()
      try checkActive()
      submitted = true
      let answer = try await api.connect(operation: operation, sdp: offer)
      guard answer.operation == operation else { throw VoiceError.connection }
      try checkActive()
      try await transport.accept(answer.sdp)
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
      if cancelled { transport.close(); return }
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
    case .job(let proposal): jobs.receive(proposal)
    case .connected: phase = .connected
    case .closed:
      cancelled = true
      transport.close()
      deadline?.cancel()
      phase = .ended
      Task { await finishRemote() }
    case .failed:
      error = VoiceError.connection.localizedDescription
      Task { await end(failed: true) }
    }
  }
  func end(failed: Bool = false) async {
    transport.close()
    guard phase != .ending && phase != .ended else { return }
    cancelled = true
    phase = .ending
    deadline?.cancel()
    await finishRemote()
    phase = failed || error != nil ? .failed : .ended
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
    muted.toggle()
    transport.mute(muted)
  }
  func toggleSpeaker() {
    do {
      try transport.speaker(!speaker)
      speaker.toggle()
    } catch { self.error = "The audio output couldn’t change. Check your connected headphones." }
  }
}
