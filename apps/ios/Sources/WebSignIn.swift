import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

@MainActor final class WebSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
  private var session: ASWebAuthenticationSession?
  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
  }
  static func random() throws -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
      throw SessionError.request
    }
    return encode(Data(bytes))
  }
  static func encode(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
  func signIn(base: URL, provider: String) async throws -> (code: String, verifier: String) {
    let verifier = try Self.random()
    let state = try Self.random()
    let challenge = Self.encode(Data(SHA256.hash(data: Data(verifier.utf8))))
    guard
      var components = URLComponents(
        url: base.appending(path: "auth/native/start"), resolvingAgainstBaseURL: false)
    else { throw SessionError.unavailable }
    components.queryItems = [
      URLQueryItem(name: "provider", value: provider),
      URLQueryItem(name: "challenge", value: challenge), URLQueryItem(name: "state", value: state)
    ]
    guard let url = components.url else { throw SessionError.unavailable }
    let callback = try await open(url)
    let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
    guard callback.scheme == "ie.margaret.app", callback.host == "auth",
      items.first(where: { $0.name == "state" })?.value == state,
      let code = items.first(where: { $0.name == "code" })?.value
    else { throw SessionError.expired }
    return (code, verifier)
  }
  func open(_ url: URL) async throws -> URL {
    guard session == nil else { throw SessionError.unavailable }
    defer { session = nil }
    return try await withCheckedThrowingContinuation { continuation in
      let web = ASWebAuthenticationSession(url: url, callbackURLScheme: "ie.margaret.app") { url, error in
        if let url {
          continuation.resume(returning: url)
        } else {
          continuation.resume(throwing: error ?? SessionError.cancelled)
        }
      }
      web.presentationContextProvider = self
      web.prefersEphemeralWebBrowserSession = true
      session = web
      if !web.start() { continuation.resume(throwing: SessionError.unavailable) }
    }
  }

}
