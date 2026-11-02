import SwiftUI

struct GmailDisconnectView: View {
  let connection: GmailConnection
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Disconnect Gmail?", close: { dismiss() }, disabled: connection.busy)
      MargaretPage {
        MargaretSection(title: connection.business) {
          Text(connection.status?.email ?? "Connected mailbox")
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
          Text(
            "Margaret will lose access to this mailbox. Previously imported enquiries will stay in your jobs."
          )
          .foregroundStyle(MargaretTheme.muted)
        }
      }
    }
    .foregroundStyle(MargaretTheme.ink)
    .background(MargaretTheme.ground)
    .safeAreaInset(edge: .bottom) {
      MargaretBottomAction {
        VStack(spacing: 8) {
          Button("Keep connected") { dismiss() }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
            .disabled(connection.busy)
          Button {
            Task {
              await connection.disconnect()
              dismiss()
            }
          } label: {
            MargaretActionLabel(
              title: "Disconnect Gmail", busy: connection.busy,
              activityLabel: "Disconnecting Gmail")
          }
          .accessibilityIdentifier("confirm-gmail-disconnect")
          .disabled(connection.busy || !connection.verified)
        }
      }
    }
    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    .interactiveDismissDisabled(connection.busy)
  }
}
