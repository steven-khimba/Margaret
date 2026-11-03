import AVFAudio
import SwiftUI

struct CallView: View {
  @State private var call: VoiceSession
  @State private var showPermissions = false
  @State private var secondsRemaining = 3
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private let contextLabel: String?
  init(api: VoiceAPI, contextLabel: String? = nil, requestedAt: ContinuousClock.Instant = .now) {
    _call = State(initialValue: VoiceSession(api: api, transport: NativeVoiceTransport(requestedAt: requestedAt)))
    self.contextLabel = contextLabel
  }
  init(call: VoiceSession) {
    _call = State(initialValue: call)
    contextLabel = nil
  }

  private var hasReadback: Bool { call.codes.capture != nil }
  private var active: Bool { call.phase == .connected }
  private var finished: Bool { call.phase == .ended || call.phase == .failed }
  private var shouldAutoClose: Bool {
    call.phase == .ended && call.endedByMargaret && call.error == nil
      && call.commercial.pending == nil && !showPermissions
  }
  private var actionTitle: String {
    if shouldAutoClose { return "Done (\(secondsRemaining))" }
    return finished ? "Done" : "End call"
  }
  private var status: String {
    switch call.phase {
    case .connecting: "Calling Margaret…"
    case .connected: call.muted ? "Microphone off" : "Connected"
    case .ending: "Ending call…"
    case .ended: call.endedByMargaret ? "Margaret ended the call" : "Call ended"
    case .failed: "Couldn’t connect"
    }
  }
  private var audioLayout: AnyLayout {
    typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
  }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Margaret.", wordmark: true)
      GeometryReader { space in
        MargaretPage {
          VStack(spacing: hasReadback ? 20 : 28) {
            Spacer(minLength: 0)
            VoiceOrb(
              phase: call.phase, muted: call.muted,
              visible: !call.jobs.showReview && !call.commercial.showReview
                && call.notes.pending == nil && call.schedule.pending == nil
                && !call.attachments.presented && !showPermissions,
              reduceMotion: reduceMotion
            )
            .frame(width: orbSize(in: space.size), height: orbSize(in: space.size))
            if call.codes.capture != nil || call.codes.notice != nil {
              CodeCaptureView(codes: call.codes)
            }
            callStatus
            if let error = call.error ?? (call.pendingJob == nil ? call.jobError : nil)
              ?? (call.notes.pending == nil ? call.notes.error : nil) {
              MargaretFeedback(text: error)
            }
            if call.needsMicrophone {
              Button("Set up microphone") { showPermissions = true }
                .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
            }
            if call.attachments.saving {
              Text("Saving attachments…").font(.callout).foregroundStyle(MargaretTheme.muted)
            }
            if !finished { audioControls }
            if !finished {
              CallSourceButtons(coordinator: call.attachments)
                .disabled(!active || call.pendingJob != nil || call.commercial.pending != nil)
            }
            if !finished { CodeCaptureMenu(codes: call.codes).disabled(!active) }
            Spacer(minLength: 0)
          }
          .frame(
            maxWidth: .infinity, minHeight: max(0, space.size.height - MargaretTheme.margin * 2))
        }
      }
      MargaretBottomAction {
        Button {
          call.hangUp()
          closeScreen()
        } label: {
          MargaretActionLabel(
            title: actionTitle, busy: call.phase == .ending,
            activityLabel: "Ending call")
            .monospacedDigit()
        }
        .buttonStyle(
          MargaretButtonStyle(
            primary: !call.codes.awaitingConfirmation, outlined: call.codes.awaitingConfirmation)
        )
        .disabled(call.phase == .ending)
      }
    }
    .background(MargaretTheme.ground)
    .interactiveDismissDisabled(!finished)
    .margaretSheet(isPresented: Binding(get: { call.jobs.showReview }, set: { _ in })) {
      if let proposal = call.pendingJob {
        VoiceJobReview(proposal: proposal, call: call)
      }
    }
    .margaretSheet(isPresented: Binding(get: { call.commercial.showReview }, set: { _ in })) {
      if let proposal = call.commercial.pending {
        VoiceCommercialView(coordinator: call.commercial, call: proposal, attachments: call.attachments)
      }
    }
    .margaretSheet(isPresented: Binding(get: { call.notes.pending != nil }, set: { _ in })) {
      VoiceNoteReview(coordinator: call.notes)
    }
    .margaretSheet(isPresented: Binding(get: { call.schedule.pending != nil }, set: { _ in })) {
      VoiceScheduleReview(coordinator: call.schedule)
    }
    .margaretSheet(isPresented: Binding(
      get: { call.attachments.presented && call.commercial.pending == nil }, set: { _ in })) {
      CallAttachmentPicker(coordinator: call.attachments)
    }
    .margaretSheet(isPresented: $showPermissions) { CallingPermissionSheet() }
    .task(id: shouldAutoClose) { await countDownToClose() }
    .task { await call.start() }
    .task(id: call.commercial.pending?.id) { await call.commercial.draft?.load() }
    .onDisappear { call.hangUp() }
    .onChange(of: call.phase) { _, phase in
      if phase == .ended && !call.endedByMargaret { closeScreen() }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background {
        call.hangUp()
        closeScreen()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
      call.hangUp()
      closeScreen()
    }
  }
  private func countDownToClose() async {
    secondsRemaining = 3
    guard shouldAutoClose else { return }
    let start = ContinuousClock.now
    for elapsed in 1...3 {
      try? await Task.sleep(until: start.advanced(by: .seconds(elapsed)), clock: .continuous)
      guard !Task.isCancelled, shouldAutoClose else { return }
      if elapsed == 3 { closeScreen() } else { secondsRemaining = 3 - elapsed }
    }
  }

  private func closeScreen() {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) { dismiss() }
  }

  private func orbSize(in space: CGSize) -> CGFloat {
    typeSize.isAccessibilitySize
      ? 120 : min(hasReadback ? 180 : 280, max(180, space.width * 0.66))
  }

  private var callStatus: some View {
    VStack(spacing: 12) {
      ZStack {
        ForEach(
          [
            "Calling Margaret…", "Connected", "Microphone off", "Ending call…", "Call ended",
            "Couldn’t connect", "Margaret ended the call"
          ],
          id: \.self
        ) { Text($0).hidden().accessibilityHidden(true) }
        Text(status).accessibilityIdentifier("call-status")
      }
      .font(.title2.weight(.semibold))
      if let contextLabel {
        Text(contextLabel).font(.callout).foregroundStyle(MargaretTheme.muted)
      }
    }
    .multilineTextAlignment(.center)
  }

  private var audioControls: some View {
    audioLayout {
      Button(call.muted ? "Unmute" : "Mute", systemImage: call.muted ? "mic.slash" : "mic") {
        call.toggleMute()
      }
      .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      .accessibilityValue(call.muted ? "Microphone off" : "Microphone on")
      Button(
        call.speaker ? "Speaker on" : "Speaker",
        systemImage: call.speaker ? "speaker.wave.2.fill" : "speaker.wave.2"
      ) {
        call.toggleSpeaker()
      }
      .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      .accessibilityLabel("Speaker")
      .accessibilityValue(call.speaker ? "On" : "Off")
    }
    .disabled(!call.canChangeAudio)
  }

}
