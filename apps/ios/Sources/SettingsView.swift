import SwiftUI

struct SettingsView: View {
  let store: MargaretStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var showPermissions = false
  @State private var documents: DocumentWorkspace

  init(store: MargaretStore) {
    self.store = store
    _documents = State(
      initialValue: DocumentWorkspace(
        api: store.session.documentAPI(),
        owner: store.session.businesses.first { $0.id == store.session.businessID }?.role == "owner"))
  }

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Settings", close: { dismiss() })
      MargaretPage {
        if let email = store.session.user?.email {
          MargaretSection(title: "Signed in as") {
            Text(email).textSelection(.enabled)
          }
        }
        if let business = store.session.businesses.first(where: {
          $0.id == store.session.businessID
        }) {
          MargaretSection(title: "Business") { Text(business.name) }
        }
        NavigationLink {
          ConnectionsView(
            connection: GmailConnection(
              api: store.session.gmailAPI(),
              owner: store.session.businesses.first { $0.id == store.session.businessID }?.role
                == "owner",
              business: store.session.businesses.first { $0.id == store.session.businessID }?.name
                ?? "Your business"))
        } label: {
          HStack {
            Text("Connections")
            Spacer()
            Image(systemName: "chevron.right").font(.footnote)
          }.frame(minHeight: 44)
        }
        .foregroundStyle(MargaretTheme.ink)
        if store.session.businesses.first(where: { $0.id == store.session.businessID })?.role
          == "owner" {
          NavigationLink("Business and bank details") { DocumentSettingsView(workspace: documents) }
            .foregroundStyle(MargaretTheme.ink).frame(minHeight: 44)
          NavigationLink("Your PDF style") { DocumentTemplateView(workspace: documents) }
            .foregroundStyle(MargaretTheme.ink).frame(minHeight: 44)
          NavigationLink("What Margaret remembers") { LearningView(workspace: store) }
            .foregroundStyle(MargaretTheme.ink).frame(minHeight: 44)
        }
        Button("Camera and microphone") { showPermissions = true }
          .buttonStyle(MargaretButtonStyle(primary: false))
        MargaretSection(title: "This pilot") {
          Text(store.modeDescription).foregroundStyle(MargaretTheme.muted)
        }
        MargaretSection(title: "Weather credits") { ForecastAttribution() }
        Button("Sign out", role: .destructive) { Task { await store.session.signOut() } }
          .buttonStyle(.plain)
          .frame(minHeight: 44)
          .foregroundStyle(MargaretTheme.danger)
      }
    }
    .background(MargaretTheme.ground)
    .toolbar(.hidden, for: .navigationBar)
    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    .sheet(isPresented: $showPermissions) { CallingPermissionSheet() }
  }
}
