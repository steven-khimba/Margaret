import SwiftUI

struct CallingWelcomeView: View {
  @Bindable var permissions: CallPermissions
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  private var ready: Bool { permissions.stage == .ready }
  private var cameraStep: Bool { permissions.stage == .camera }
  private var access: CaptureAccess { cameraStep ? permissions.camera : permissions.microphone }
  private var undecided: Bool { !ready && access == .notDetermined }
  private var title: String {
    if ready { return "You’re ready." }
    return cameraStep ? "A clearer picture.\nA better quote." : "A little setup.\nThen, just call."
  }
  private var explanation: String {
    if ready {
      return permissions.microphone == .allowed
        ? "Call Margaret with one tap. Your camera permission is set for job and quote photos."
        : "Your jobs and written notes are ready. You can enable your microphone in Settings whenever you want to call."
    }
    return cameraStep
      ? "Allow camera access for taking pictures of the work you’re quoting."
      : "Give Margaret access to your microphone so you can talk things through."
  }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Margaret.", wordmark: true)
      MargaretPage {
        VStack(alignment: .leading, spacing: 24) {
          Image(systemName: ready ? "checkmark.circle" : (cameraStep ? "camera" : "mic"))
            .font(.system(size: 52, weight: .light))
            .foregroundStyle(ready ? MargaretTheme.accent : MargaretTheme.ink)
            .accessibilityHidden(true)
            .padding(.top, 32)
          Text(title)
            .font(.largeTitle.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
          Text(explanation).font(.title3).foregroundStyle(MargaretTheme.muted)
          MargaretSection(
            title: cameraStep
              ? "Only when you choose" : (ready ? "Your permissions" : "Only when you call")
          ) {
            Text(
              cameraStep
                ? "Camera access is optional. You can change either permission in iPhone Settings."
                : "Your microphone stays off until you start a call, and turns off when the call ends."
            )
            .foregroundStyle(MargaretTheme.muted)
          }
          if !ready && access == .denied {
            MargaretFeedback(
              text: cameraStep
                ? "Camera access is off. You can turn it on in Settings, or continue without it."
                : "Microphone access is off. You can turn it on in Settings, or continue with jobs and written notes."
            )
            Button("Open Settings") {
              if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }.buttonStyle(MargaretButtonStyle(primary: false))
          }
          if let error = permissions.error {
            MargaretFeedback(text: error)
            Button("Continue without saving") { permissions.continueWithoutSaving() }
              .buttonStyle(MargaretButtonStyle(primary: false))
          }
        }
      }
      MargaretBottomAction {
        VStack(spacing: 12) {
          Button {
            if undecided {
              Task {
                if cameraStep {
                  await permissions.enableCamera()
                } else {
                  await permissions.enableMicrophone()
                }
              }
            } else if permissions.stage == .microphone {
              permissions.advanceToCamera()
            } else {
              permissions.finish()
            }
          } label: {
            MargaretActionLabel(
              title: ready || (cameraStep && !undecided) ? "Continue to Margaret" : "Continue",
              busy: permissions.busy, activityLabel: "Waiting for permission")
          }
          .disabled(permissions.busy)
          .accessibilityIdentifier("calling-setup-continue")
          if undecided {
            Button("Not now") {
              if cameraStep { permissions.finish() } else { permissions.advanceToCamera() }
            }.buttonStyle(MargaretButtonStyle(primary: false)).disabled(permissions.busy)
          }
        }
      }
    }
    .background(MargaretTheme.ground)
    .onChange(of: scenePhase) { _, phase in if phase == .active { permissions.refresh() } }
  }
}

struct CallingPermissionSheet: View {
  @State private var permissions: CallPermissions
  @Environment(\.dismiss) private var dismiss
  init(permissions: CallPermissions = CallPermissions(completed: false)) {
    _permissions = State(initialValue: permissions)
  }
  var body: some View {
    CallingWelcomeView(permissions: permissions)
      .presentationDragIndicator(.visible)
      .onChange(of: permissions.complete) { _, complete in if complete { dismiss() } }
  }
}
