import SwiftUI

struct SignInView: View {
  @Bindable var session: AuthSession
  @State private var email = ""
  @State private var code = ""
  var body: some View {
    NavigationStack {
      Form {
        Section {
          VStack(alignment: .leading, spacing: 10) {
            Text("A little less admin.").font(.title2.weight(.semibold))
            Text("Your jobs and notes, together.")
              .foregroundStyle(.secondary)
          }.padding(.vertical, 12)
        }
        Section {
          ForEach(["Apple", "Google", "Microsoft"], id: \.self) { provider in
            Button("Continue with \(provider)") {
              Task { await session.social(provider.lowercased()) }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
          }
        }
        Section {
          TextField(
            "Email", text: $email,
            prompt: Text("Email").foregroundColor(Color(uiColor: .secondaryLabel))
          )
          .textContentType(.emailAddress).keyboardType(.emailAddress)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
          .disabled(session.codeSent)
          if session.codeSent {
            TextField(
              "Sign-in code", text: $code,
              prompt: Text("Sign-in code").foregroundColor(Color(uiColor: .secondaryLabel))
            )
            .textContentType(.oneTimeCode).keyboardType(.numberPad)
            Button("Sign in") { Task { await session.signIn(email: email, code: code) } }
              .disabled(code.count != 6)
            Button("Use another email or resend") {
              session.codeSent = false
              code = ""
            }
          } else {
            Button("Email me a code") { Task { await session.sendCode(email: email) } }
              .disabled(!email.contains("@"))
          }
        } footer: {
          if session.codeSent { Text("Your code is on its way. It’s good for five minutes.") }
        }
        if session.busy { ProgressView("Signing in…") }
        if let error = session.error { Text(error).foregroundStyle(.red) }
      }
      .disabled(session.busy)
      .navigationTitle("Margaret.")
    }
  }
}
struct BusinessView: View {
  @Bindable var session: AuthSession
  @State private var name = ""
  @State private var country = "IE"
  var body: some View {
    NavigationStack {
      Form {
        if session.businesses.isEmpty {
          TextField("Business name", text: $name)
          Picker("Country", selection: $country) {
            Text("Ireland · EUR").tag("IE")
            Text("United Kingdom · GBP").tag("GB")
          }
          Button("Set up my business") {
            Task { await session.createBusiness(name: name, country: country) }
          }
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } else {
          ForEach(session.businesses) { business in
            Button(business.name) { session.businessID = business.id }
          }
        }
        if let error = session.error {
          Text(error).foregroundStyle(.red)
          Button("Try again") { Task { await session.retry() } }
        }
        Button("Sign out") { Task { await session.signOut() } }
      }
      .disabled(session.busy)
      .navigationTitle("Your business")
    }
  }
}
struct WorkspaceView: View {
  @State private var store: MargaretStore
  init(session: AuthSession) { _store = State(initialValue: MargaretStore(session: session)) }
  var body: some View { HomeView(store: store) }
}
