import SwiftUI

struct ConnectionsView: View {
  @State var connection: GmailConnection
  @Environment(\.dismiss) private var dismiss
  @State var confirmDisconnect = false

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(
        title: "Connections", back: { dismiss() }, disabled: connection.busy)
      MargaretPage {
        MargaretSection(title: "Gmail") {
          Text(connection.business).foregroundStyle(MargaretTheme.muted)
          if !connection.owner {
            Text("Only the business owner can connect or disconnect a mailbox.")
          } else if let status = connection.status {
            if !connection.verified {
              Text("Connection needs checking").font(.headline)
            } else if status.connected {
              Label("Connected", systemImage: "checkmark.circle")
                .foregroundStyle(MargaretTheme.accent)
            } else {
              Text("Not connected").font(.headline)
            }
            if let email = status.email {
              Text(email).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
            if !status.available {
              Text("Gmail connections aren’t available on this server yet.")
                .foregroundStyle(MargaretTheme.muted)
            }
          }
          if let error = connection.error { MargaretFeedback(text: error) }
          if let notice = connection.notice {
            Text(notice).font(.callout).foregroundStyle(MargaretTheme.muted)
          }
          if connection.status?.connected != true {
            Text("Connect a personal Gmail or Google Workspace account for this business.")
              .foregroundStyle(MargaretTheme.muted)
          }
        }
        MargaretSection(title: "Read-only access") {
          Text("Margaret can read emails and import enquiries you choose in the web workspace.")
          Text("This connection cannot send mail, create Gmail drafts or change your inbox.")
            .foregroundStyle(MargaretTheme.muted)
        }
        if connection.owner, connection.status?.connected == true {
          MargaretSection(title: "Disconnect") {
            Text(
              "Remove Margaret’s stored Gmail access. Previously imported enquiries stay in your jobs."
            )
            .foregroundStyle(MargaretTheme.muted)
            Button("Disconnect Gmail") { confirmDisconnect = true }
              .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
              .disabled(connection.busy || !connection.verified)
            Text("You can also revoke access in your Google Account’s third-party connections.")
              .font(.footnote).foregroundStyle(MargaretTheme.muted)
          }
        }
      }
      .accessibilityIdentifier("gmail-connection-content")
    }
    .foregroundStyle(MargaretTheme.ink)
    .background(MargaretTheme.ground)
    .toolbar(.hidden, for: .navigationBar)
    .presentationDetents([.large])
    .interactiveDismissDisabled(connection.busy)
    .safeAreaInset(edge: .bottom) {
      if connection.owner {
        MargaretBottomAction {
          if !connection.verified {
            Button {
              Task { await connection.refresh() }
            } label: {
              MargaretActionLabel(
                title: "Check connection", busy: connection.busy,
                activityLabel: "Checking connection")
            }
            .disabled(connection.busy)
          } else {
            Button {
              Task { await connection.connect() }
            } label: {
              MargaretActionLabel(
                title: connection.status?.connected == true ? "Reconnect Gmail" : "Connect Gmail",
                busy: connection.busy, activityLabel: "Connecting Gmail")
            }
            .disabled(connection.busy || connection.status?.available != true)
          }
        }
      }
    }
    .margaretSheet(isPresented: $confirmDisconnect) {
      GmailDisconnectView(connection: connection)
    }
    .task { await connection.refresh() }
  }
}
