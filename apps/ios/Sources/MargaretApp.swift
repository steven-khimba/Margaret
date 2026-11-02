import SwiftUI

@main struct MargaretApp: App {
  @State private var session = AuthSession()
  @State private var permissions = CallPermissions(
    completed: CallPermissions.testCompletionOverride)
  var body: some Scene {
    WindowGroup {
      Group {
        if session.loading || session.finishingSignIn {
          ProgressView("Opening Margaret…")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MargaretTheme.ground)
        } else if session.user == nil {
          SignInView(session: session)
        } else if !permissions.complete {
          CallingWelcomeView(permissions: permissions)
        } else if let businessID = session.businessID {
          WorkspaceView(session: session).id(businessID)
        } else {
          BusinessView(session: session)
        }
      }
      .tint(MargaretTheme.ink)
      .task { await session.restore() }
    }
  }
}
