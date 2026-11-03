import Foundation
import Observation

@MainActor @Observable final class VoiceSession {
  enum Phase { case connecting, connected, ending, ended, failed }
  private(set) var phase: Phase = .connecting
  private(set) var muted = false
  private(set) var speaker = false
  private(set) var error: String?
  private(set) var needsMicrophone = false
  private(set) var endedByMargaret = false
  let attachments: CallAttachmentCoordinator
  let commercial: VoiceCommercialCoordinator
  let schedule: VoiceScheduleCoordinator
  let jobs: VoiceJobCoordinator
  let notes: VoiceNoteCoordinator
  let eircode: CallEircodeState
  let codes: VoiceCaptureCoordinator
  private let addresses: VoiceAddressCoordinator
  private let forecasts: VoiceWeatherCoordinator
  private let jobSearch: VoiceJobSearchCoordinator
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
  private var exchange = VoiceExchange()
  private var exchangeTimer: Task<Void, Never>?
  private var pendingExchange: VoiceExchange.Action?
  private var endedCaptures: Set<String> = []
  private var deadline: Task<Void, Never>?
  private var cleanup: Task<Void, Never>?
  var canChangeAudio: Bool { phase == .connecting || phase == .connected }

  init(
    api: VoiceAPI, transport: any VoiceTransport = NativeVoiceTransport(),
    tone: any CallTone = NativeCallTone(), addressLookup: EircodeLookup = EircodeLookup(),
    weatherLookup: WeatherLookup? = nil
  ) {
    let display = CallEircodeState()
    eircode = display
    codes = VoiceCaptureCoordinator(transport: transport, display: display)
    schedule = VoiceScheduleCoordinator(api: api, transport: transport)
    jobs = VoiceJobCoordinator(api: api, transport: transport)
    jobSearch = VoiceJobSearchCoordinator(api: api, transport: transport)
    notes = VoiceNoteCoordinator(api: api, transport: transport)
    commercial = VoiceCommercialCoordinator(api: api, transport: transport)
    attachments = CallAttachmentCoordinator(api: api, transport: transport)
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
    attachments.onOpen = { [weak self] in self?.codes.stop() }
    attachments.selected = { [weak self] job in
      guard let self, api.context.customerId == nil, api.context.jobId == nil else { return }
      self.commercial.bindSavedJob(job)
      self.notes.bindSavedJob(job)
      self.schedule.bindSavedJob(job)
    }
    attachments.queue = { [weak self] bundle in
      guard let self else { throw VoiceError.ended }
      try self.commercial.queueAttachments(bundle)
    }
    attachments.estimateChanged = { [weak self] document in
      guard let draft = self?.commercial.draft, draft.document?.id == document.id else { return }
      await draft.accept(document)
    }
    jobs.saved = { [weak self] job in
      guard let self, !self.cancelled, api.context.customerId == nil, api.context.jobId == nil else { return }
      self.commercial.bindSavedJob(job)
      self.notes.bindSavedJob(job)
      self.schedule.bindSavedJob(job)
      self.attachments.bindSavedJob(job)
    }
  }
  func start() async {
    guard !started, !cancelled else { return }
    started = true
    ringing = true
    let availability = Task { try await api.available() }
    defer { availability.cancel() }
    await tone.start()
    do {
      try checkActive()
      guard try await availability.value else { throw VoiceError.unavailable }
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
    case .draftRevision(let revision):
      Task { await commercial.revisePDF(revision, blocked: attachments.reviewing) }
    case .pdfReview(let review):
      let keep = review.keepLayout || exchange.action == .keepLayout(review.key)
      Task { await commercial.finishPDF(.init(id: review.id, key: review.key, keepLayout: keep),
        blocked: attachments.reviewing) }
    case .endCall: endFromMargaret()
    case .connected: connected()
    case .closed: remoteClosed()
    case .failed:
      error = VoiceError.connection.localizedDescription
      Task { await end(failed: true) }
    default: receiveWork(event)
    }
  }
  private func endFromMargaret() {
    endedByMargaret = true
    hangUp()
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
  private func remoteClosed() { hangUp() }

  /// Invalidate the call immediately. Cleanup owns its lifetime after the view closes.
  func hangUp() { beginEnding(failed: false) }

  func end(failed: Bool = false) async {
    beginEnding(failed: failed)
    await cleanup?.value
  }
  private func beginEnding(failed: Bool) {
    guard !cancelled else { return }
    cancelled = true
    welcome = nil
    addresses.close()
    forecasts.close()
    jobSearch.close()
    eircodes.close()
    codes.close()
    attachments.close()
    jobs.close()
    commercial.close()
    notes.close()
    schedule.close()
    exchangeTimer?.cancel()
    exchange = VoiceExchange()
    deadline?.cancel()
    transport.onEvent = nil
    transport.close()
    phase = failed || error != nil ? .failed : .ended
    cleanup = Task {
      // Provider acknowledgement and audio teardown must not delay each other or dismissal.
      async let audio: Void = stopRinging()
      async let remote: Void = finishRemote()
      await transport.finishClosing()
      _ = await (audio, remote)
      if error != nil { phase = .failed }
    }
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
    guard canChangeAudio else { return }
    muted.toggle()
    transport.mute(muted)
  }
  func toggleSpeaker() {
    guard canChangeAudio else { return }
    do {
      try transport.speaker(!speaker)
      speaker.toggle()
    } catch { self.error = "The audio output couldn’t change. Check your connected headphones." }
  }
}

extension VoiceSession {
  private func receiveWork(_ event: VoiceEvent) {
    if attachments.reviewing, let id = reviewID(event) {
      do {
        try transport.toolResult(callID: id, output: VoiceToolOutput(status: "busy_reviewing_attachments"))
      } catch { self.error = VoiceError.connection.localizedDescription }
      return
    }
    switch event {
    case .endCapture(let id): endCapture(id)
    case .schedule(let proposal):
      prepareReview()
      schedule.receive(proposal, busy: pendingJob != nil || notes.pending != nil
        || commercial.pending != nil || codes.awaitingConfirmation)
    case .capture, .inputFragment, .assistantFragment, .captureBoundary: receiveCapture(event)
    case .note(let proposal):
      prepareReview()
      notes.receive(proposal, busy: pendingJob != nil || commercial.pending != nil
        || schedule.pending != nil || codes.awaitingConfirmation)
    case .commercial(let proposal):
      prepareReview()
      commercial.receive(proposal, busy: pendingJob != nil || notes.pending != nil
        || schedule.pending != nil || codes.awaitingConfirmation)
    case .job(let proposal): receiveJob(proposal)
    default: receiveLookup(event)
    }
  }
  private func reviewID(_ event: VoiceEvent) -> String? {
    switch event {
    case .job(let call): call.id
    case .commercial(let call): call.id
    case .note(let call): call.id
    case .schedule(let call): call.id
    default: nil
    }
  }
  private func prepareReview() {
    commercial.dismissCompletedDraft()
    if !codes.awaitingConfirmation { codes.stop() }
  }
  private func receiveLookup(_ event: VoiceEvent) {
    switch event {
    case .address(let lookup): addresses.receive(lookup)
    case .weather(let call): forecasts.receive(call)
    case .jobSearch(let call): jobSearch.receive(call)
    case .eircodeCheck(let call): eircodes.receive(call)
    default: break
    }
  }
  private func endCapture(_ id: String) {
    guard endedCaptures.insert(id).inserted else { return }
    codes.stop()
    do {
      try transport.toolResult(callID: id,
        output: VoiceToolOutput(status: "code_capture_closed_call_transcript_unchanged"))
    } catch { self.error = VoiceError.connection.localizedDescription }
  }
  private func receiveJob(_ proposal: VoiceJobProposal) {
    prepareReview()
    guard commercial.pending != nil || notes.pending != nil
      || schedule.pending != nil || codes.awaitingConfirmation else {
      jobs.receive(proposal)
      return
    }
    do {
      try transport.toolResult(callID: proposal.id, output: VoiceToolOutput(status: "busy_reviewing_details"))
    } catch { self.error = VoiceError.connection.localizedDescription }
  }
  private func observe(_ fragment: VoiceInputFragment, from speaker: VoiceExchange.Speaker) {
    guard phase == .connected else { return }
    exchange.append(fragment, from: speaker, reviewKey: commercial.layoutReviewKey)
    let next = exchange.action
    if next == pendingExchange { return }
    exchangeTimer?.cancel()
    pendingExchange = next
    guard let action = next else { return }
    exchangeTimer = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(1100)) } catch { return }
      guard let self, !cancelled, phase == .connected, exchange.action == action else { return }
      switch action {
      case .endCall: endFromMargaret()
      case .keepLayout(let key):
        await commercial.keepVisibleLayout(key: key, blocked: attachments.reviewing)
      }
    }
  }
  private func receiveCapture(_ event: VoiceEvent) {
    switch event {
    case .capture(let call):
      if pendingJob != nil || commercial.pending != nil || notes.pending != nil || schedule.pending != nil {
        do {
          try transport.toolResult(
            callID: call.id, output: VoiceToolOutput(status: "busy_reviewing_details"))
        } catch { self.error = VoiceError.connection.localizedDescription }
      } else {
        codes.receive(call)
      }
    case .assistantFragment(let fragment): observe(fragment, from: .assistant)
    case .inputFragment(let fragment):
      observe(fragment, from: .caller)
      codes.receive(fragment)
    case .captureBoundary(let boundary): codes.receive(boundary)
    default: break
    }
  }
}
