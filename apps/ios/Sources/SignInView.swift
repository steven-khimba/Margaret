import SwiftUI

struct SignInView: View {
  @Bindable var session: AuthSession
  @State private var showEmail = false
  @State private var email = ""
  @State private var code = ""
  @State private var activeProvider: String?

  var body: some View {
    GeometryReader { geometry in
      let spacious = geometry.size.height > 500
      ScrollView {
        VStack(spacing: spacious ? 32 : 16) {
          if spacious { Spacer(minLength: 32) }
          Text("Margaret.")
            .font(.system(.largeTitle, design: .serif, weight: .medium))
            .accessibilityAddTraits(.isHeader)
          if spacious { Spacer(minLength: 48) }
          VStack(spacing: 16) {
            Text("Continue with:")
              .font(.subheadline)
              .foregroundStyle(MargaretTheme.muted)
            VStack(spacing: 12) {
              ForEach(["Apple", "Google", "Microsoft"], id: \.self) { provider in
                Button {
                  activeProvider = provider
                  Task {
                    await session.social(provider.lowercased())
                    activeProvider = nil
                  }
                } label: {
                  MargaretActionLabel(
                    title: provider, busy: session.busy && activeProvider == provider,
                    activityLabel: "Signing in")
                }
                .accessibilityLabel("Continue with \(provider)")
                .buttonStyle(MargaretButtonStyle(primary: provider == "Apple", outlined: true))
              }
              Button { showEmail = true } label: {
                Text("Email")
              }
              .accessibilityLabel("Continue with email")
              .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
            }
            .disabled(session.busy)
          }
          if !showEmail { SignInFeedback(session: session) }
        }
        .frame(maxWidth: 420, minHeight: max(0, geometry.size.height - 48))
        .padding(MargaretTheme.margin)
        .frame(maxWidth: .infinity)
      }
      .background(MargaretTheme.ground)
      .margaretFullScreenCover(isPresented: $showEmail) {
        EmailSignInView(session: session, email: $email, code: $code)
      }
    }
  }
}

private struct EmailSignInView: View {
  @Bindable var session: AuthSession
  @Binding var email: String
  @Binding var code: String
  private enum Field { case email, code }
  @FocusState private var focusedField: Field?
  @Environment(\.dismiss) private var dismiss

  private func dismissKeyboard() { focusedField = nil }

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(
        title: session.codeSent ? "Check your email" : "Sign in with email",
        back: { dismiss() }, disabled: session.busy, busy: session.busy,
        activityLabel: "Signing in")
      MargaretPage(keyboardActive: focusedField != nil, dismissKeyboard: dismissKeyboard) {
        emailForm
        SignInFeedback(session: session)
      }
    }
    .background(MargaretTheme.ground)
    .interactiveDismissDisabled(session.busy)
  }

  private var emailForm: some View {
    VStack(alignment: .leading, spacing: 20) {
      if session.codeSent {
        Text("We sent a code to \(email). It’s good for five minutes.")
          .font(.body).foregroundStyle(MargaretTheme.muted)
          .fixedSize(horizontal: false, vertical: true)
        MargaretField(title: "Sign-in code") {
          TextField(
            "Sign-in code", text: $code,
            prompt: Text("6-digit code").foregroundStyle(MargaretTheme.muted)
          )
          .accessibilityLabel("Sign-in code")
          .focused($focusedField, equals: .code)
          .textContentType(.oneTimeCode)
          .keyboardType(.numberPad)
        }
        Button("Sign in") { Task { await session.signIn(email: email, code: code) } }
          .buttonStyle(MargaretButtonStyle())
          .disabled(code.count != 6)
        Button("Use another email or resend") {
          session.codeSent = false
          session.error = nil
          code = ""
        }
        .buttonStyle(MargaretButtonStyle(primary: false))
      } else {
        MargaretField(title: "Email address") {
          TextField(
            "Email", text: $email,
            prompt: Text("you@example.com").foregroundStyle(MargaretTheme.muted)
          )
          .accessibilityLabel("Email")
          .focused($focusedField, equals: .email)
          .textContentType(.emailAddress)
          .keyboardType(.emailAddress)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        }
        Button("Email me a code") {
          email = email.trimmingCharacters(in: .whitespacesAndNewlines)
          Task { await session.sendCode(email: email) }
        }
        .buttonStyle(MargaretButtonStyle())
        .disabled(!email.contains("@"))
      }
    }
    .disabled(session.busy)
  }
}

private struct SignInFeedback: View {
  @Bindable var session: AuthSession
  var body: some View {
    if let error = session.error { MargaretFeedback(text: error) }
  }
}

struct BusinessView: View {
  @Bindable var session: AuthSession
  @State private var name = ""
  @State private var country = "IE"
  @FocusState private var editingName: Bool

  private func dismissKeyboard() { editingName = false }

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Your business", busy: session.busy, activityLabel: "Opening your business")
      MargaretPage(keyboardActive: editingName, dismissKeyboard: dismissKeyboard) {
        if session.businesses.isEmpty {
          Text("Keep your jobs and notes together.")
            .foregroundStyle(MargaretTheme.muted)
          MargaretField(title: "Business name") {
            TextField(
              "Business name", text: $name,
              prompt: Text("The name you work under").foregroundStyle(MargaretTheme.muted)
            )
            .textContentType(.organizationName)
            .accessibilityLabel("Business name")
            .focused($editingName)
            .submitLabel(.done)
            .onSubmit { editingName = false }
          }
          MargaretField(title: "Country") {
            Picker("Country", selection: $country) {
              Text("Ireland · EUR").tag("IE")
              Text("United Kingdom · GBP").tag("GB")
            }
            .labelsHidden()
            .tint(MargaretTheme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          Button("Set up my business") {
            Task { await session.createBusiness(name: name, country: country) }
          }
          .buttonStyle(MargaretButtonStyle())
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } else {
          Text("Choose the business you’re working on.").foregroundStyle(MargaretTheme.muted)
          ForEach(session.businesses) { business in
            Button {
              session.businessID = business.id
            } label: {
              HStack {
                Text(business.name)
                Spacer()
                Image(systemName: "chevron.right")
              }
              .frame(minHeight: 52)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
        if let error = session.error {
          MargaretFeedback(text: error)
          Button("Try again") { Task { await session.retry() } }
            .buttonStyle(MargaretButtonStyle(primary: false))
        }
        Button("Sign out", role: .destructive) { Task { await session.signOut() } }
          .buttonStyle(.plain)
          .frame(minHeight: 44)
          .foregroundStyle(MargaretTheme.danger)
      }
      .disabled(session.busy)
    }
    .background(MargaretTheme.ground)
  }
}

struct WorkspaceView: View {
  @State private var store: MargaretStore
  init(session: AuthSession) { _store = State(initialValue: MargaretStore(session: session)) }
  var body: some View { HomeView(store: store) }
}
