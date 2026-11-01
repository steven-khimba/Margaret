import SwiftUI

@main struct MargaretApp: App {
  @State private var session = AuthSession()
  var body: some Scene {
    WindowGroup {
      Group {
        if session.loading {
          ProgressView("Opening Margaret…")
        } else if session.user == nil {
          SignInView(session: session)
        } else if let businessID = session.businessID {
          WorkspaceView(session: session).id(businessID)
        } else {
          BusinessView(session: session)
        }
      }
      .tint(MargaretTheme.accent)
      .task { await session.restore() }
    }
  }
}
