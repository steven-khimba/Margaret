import AuthenticationServices
import CryptoKit
import UIKit

struct AppleIdentity: Encodable, Sendable {
  let token: String
  let nonce: String
}

struct AppleSignInBody: Encodable {
  let provider = "apple"
  let idToken: AppleIdentity
}

@MainActor final class AppleSignIn: NSObject, ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding {
  private var controller: ASAuthorizationController?
  private var continuation: CheckedContinuation<AppleIdentity, Error>?
  private var nonce = ""
  private var state = ""

  static func request(nonce: String, state: String) -> ASAuthorizationAppleIDRequest {
    let request = ASAuthorizationAppleIDProvider().createRequest()
    request.requestedScopes = [.email]
    request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    request.state = state
    return request
  }

  static func identity(token: Data?, state: String?, expectedState: String, nonce: String) throws
    -> AppleIdentity {
    guard !expectedState.isEmpty, state == expectedState, !nonce.isEmpty,
      let token, let value = String(data: token, encoding: .utf8), !value.isEmpty
    else { throw SessionError.request }
    return AppleIdentity(token: value, nonce: nonce)
  }

  func signIn() async throws -> AppleIdentity {
    guard continuation == nil else { throw SessionError.request }
    nonce = try WebSignIn.random()
    state = try WebSignIn.random()
    return try await withCheckedThrowingContinuation { continuation in
      self.continuation = continuation
      let controller = ASAuthorizationController(
        authorizationRequests: [Self.request(nonce: nonce, state: state)])
      controller.delegate = self
      controller.presentationContextProvider = self
      self.controller = controller
      controller.performRequests()
    }
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
  }

  func authorizationController(
    controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
      finish(.failure(SessionError.request))
      return
    }
    finish(Result {
      try Self.identity(
        token: credential.identityToken, state: credential.state, expectedState: state, nonce: nonce)
    })
  }

  func authorizationController(
    controller: ASAuthorizationController, didCompleteWithError error: Error
  ) {
    if let error = error as? ASAuthorizationError, error.code == .canceled {
      finish(.failure(CancellationError()))
    } else {
      finish(.failure(SessionError.request))
    }
  }

  private func finish(_ result: Result<AppleIdentity, Error>) {
    let pending = continuation
    continuation = nil
    controller = nil
    nonce = ""
    state = ""
    pending?.resume(with: result)
  }
}
