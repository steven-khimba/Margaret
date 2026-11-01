import AVFAudio
import SwiftUI

struct CallView: View {
  @State private var call: VoiceSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var typeSize
  init(api: VoiceAPI) { _call = State(initialValue: VoiceSession(api: api)) }
  init(call: VoiceSession) { _call = State(initialValue: call) }

  private var active: Bool { call.phase == .connected }
  private var finished: Bool { call.phase == .ended || call.phase == .failed }
  private var status: String {
    switch call.phase {
    case .connecting: "Connecting…"
    case .connected: call.muted ? "Microphone off" : "Connected"
    case .ending: "Ending call…"
    case .ended: "Call ended"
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
      MargaretPage {
        VStack(alignment: .leading, spacing: 20) {
          ZStack(alignment: .topLeading) {
            ForEach(
              ["Connecting…", "Connected", "Microphone off", "Ending call…", "Call ended", "Couldn’t connect"],
              id: \.self
            ) {
              Text($0).hidden().accessibilityHidden(true)
            }
            Text(status).accessibilityIdentifier("call-status")
          }
          .font(.headline)
          Text("AI voice assistant")
            .foregroundStyle(MargaretTheme.muted)
          audioLayout {
            Button(call.muted ? "Unmute" : "Mute", systemImage: call.muted ? "mic.slash" : "mic") {
              call.toggleMute()
            }
            .buttonStyle(MargaretButtonStyle(primary: false))
            Button("Speaker", systemImage: call.speaker ? "speaker.wave.2.fill" : "speaker.wave.2") {
              call.toggleSpeaker()
            }
            .buttonStyle(MargaretButtonStyle(primary: false))
            .accessibilityValue(call.speaker ? "On" : "Off")
          }
          .disabled(!active)
          if let error = call.error ?? (call.pendingJob == nil ? call.jobError : nil) { MargaretFeedback(text: error) }
          Text("Ask Margaret to add a job. Review the details before saving.")
          .font(.callout).foregroundStyle(MargaretTheme.muted)
          Text("Calls end when you leave the app.")
            .font(.callout).foregroundStyle(MargaretTheme.muted)
        }
      }
      MargaretBottomAction {
        Button {
          Task { if finished { dismiss() } else { await call.end() } }
        } label: {
          MargaretActionLabel(
            title: finished ? "Done" : "End call", busy: call.phase == .ending,
            activityLabel: "Ending call")
        }
        .disabled(call.phase == .ending)
      }
    }
    .background(MargaretTheme.ground)
    .interactiveDismissDisabled(!finished)
    .sheet(isPresented: Binding(get: { call.pendingJob != nil }, set: { _ in })) {
      if let proposal = call.pendingJob {
        VoiceJobReview(proposal: proposal, call: call).environment(\.dynamicTypeSize, typeSize)
      }
    }
    .task { await call.start() }
    .onDisappear { Task { await call.end() } }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { Task { await call.end() } }
    }
    .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
      Task { await call.end() }
    }
  }
}
