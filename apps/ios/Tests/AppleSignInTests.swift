import AuthenticationServices
import CryptoKit
import XCTest

@testable import Margaret

@MainActor final class AppleSignInTests: XCTestCase {
  func testNativeRequestBindsStateAndHashedNonce() {
    let request = AppleSignIn.request(nonce: "request-nonce", state: "request-state")
    XCTAssertEqual(request.state, "request-state")
    XCTAssertEqual(request.requestedScopes, [.email])
    let hash = SHA256.hash(data: Data("request-nonce".utf8))
      .map { String(format: "%02x", $0) }.joined()
    XCTAssertEqual(request.nonce, hash)
  }

  func testIdentityRequiresMatchingStateAndReadableToken() throws {
    let identity = try AppleSignIn.identity(
      token: Data("identity-token".utf8), state: "state", expectedState: "state", nonce: "nonce")
    XCTAssertEqual(identity.token, "identity-token")
    XCTAssertEqual(identity.nonce, "nonce")
    XCTAssertThrowsError(try AppleSignIn.identity(
      token: Data("token".utf8), state: "other", expectedState: "state", nonce: "nonce"))
    XCTAssertThrowsError(try AppleSignIn.identity(
      token: nil, state: "state", expectedState: "state", nonce: "nonce"))
    XCTAssertThrowsError(try AppleSignIn.identity(
      token: Data(), state: "state", expectedState: "state", nonce: "nonce"))
    XCTAssertThrowsError(try AppleSignIn.identity(
      token: Data([0xff]), state: "state", expectedState: "state", nonce: "nonce"))
  }

  func testAppleUsesDirectTokenExchangeAndRefreshesWorkspaceSession() async throws {
    let location = try XCTUnwrap(URL(string: "https://\(UUID().uuidString).example.test"))
    defer { try? SessionKeychain.save(nil, account: location.absoluteString) }
    var paths: [String] = []
    let session = AuthSession(serviceURL: location, transport: { request in
      let url = try XCTUnwrap(request.url)
      paths.append(url.path)
      let json: String
      switch url.path {
      case "/auth/sign-in/social":
        struct Body: Decodable { let provider: String; let idToken: Identity }
        struct Identity: Decodable { let token: String; let nonce: String }
        let body = try JSONDecoder().decode(Body.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(body.provider, "apple")
        XCTAssertEqual(body.idToken.token, "signed-identity")
        XCTAssertEqual(body.idToken.nonce, "original-nonce")
        json = "{\"token\":\"margaret-session\"}"
      case "/auth/session":
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer margaret-session")
        json = "{\"user\":{\"id\":\"owner\",\"email\":\"owner@example.test\"}}"
      case "/api/businesses": json = "[]"
      default: throw URLError(.unsupportedURL)
      }
      return (Data(json.utf8), try XCTUnwrap(
        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
    }, appleSignIn: { AppleIdentity(token: "signed-identity", nonce: "original-nonce") })
    await session.social("apple")
    XCTAssertEqual(paths, ["/auth/sign-in/social", "/auth/session", "/api/businesses"])
    XCTAssertEqual(session.user?.id, "owner")
    XCTAssertEqual(SessionKeychain.read(account: location.absoluteString), "margaret-session")
    XCTAssertNil(session.error)
    XCTAssertFalse(session.busy)
  }

  func testCancelledAppleSignInDoesNotContactBackendOrShowError() async throws {
    let url = try XCTUnwrap(URL(string: "https://example.test"))
    let session = AuthSession(serviceURL: url, transport: { _ in
      XCTFail("Cancelled sign-in contacted backend")
      throw URLError(.unsupportedURL)
    }, appleSignIn: { throw CancellationError() })
    await session.social("apple")
    XCTAssertNil(session.user)
    XCTAssertNil(session.error)
    XCTAssertFalse(session.busy)
  }

  func testLateAppleCredentialCannotUndoSignOut() async throws {
    let url = try XCTUnwrap(URL(string: "https://example.test"))
    var pending: CheckedContinuation<AppleIdentity, Error>?
    let session = AuthSession(serviceURL: url, transport: { _ in
      XCTFail("Stale Apple credential contacted backend")
      throw URLError(.unsupportedURL)
    }, appleSignIn: {
      try await withCheckedThrowingContinuation { pending = $0 }
    })
    let signIn = Task { await session.social("apple") }
    for _ in 0..<100 {
      if pending != nil { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let continuation = try XCTUnwrap(pending)
    await session.signOut()
    continuation.resume(returning: AppleIdentity(token: "late", nonce: "old"))
    await signIn.value
    XCTAssertNil(session.user)
    XCTAssertNil(session.error)
    XCTAssertFalse(session.busy)
  }
}
