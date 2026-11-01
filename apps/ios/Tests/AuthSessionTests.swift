import XCTest
@testable import Margaret

@MainActor final class AuthSessionTests: XCTestCase {
    private struct Reply: Decodable { let ok: Bool }
    @MainActor private final class Backend {
        var suspended: CheckedContinuation<(Data, URLResponse), Error>?
        var offlineSignOut = false
        var holdSignOut = false
        func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
            let url = try XCTUnwrap(request.url)
            let bearer = request.value(forHTTPHeaderField: "Authorization") ?? ""
            switch url.path {
            case "/api/slow":
                return try await withCheckedThrowingContinuation { suspended = $0 }
            case "/auth/sign-out":
                if holdSignOut { return try await withCheckedThrowingContinuation { suspended = $0 } }
                if offlineSignOut { throw URLError(.notConnectedToInternet) }
                return try reply(url, "{}")
            case "/auth/sign-in/email-otp":
                let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
                let account = body["email"] == "b@example.test" ? "b" : "a"
                return try reply(url, "{\"token\":\"\(account)\"}")
            case "/auth/session":
                let account = bearer == "Bearer b" ? "b" : "a"
                return try reply(url, "{\"user\":{\"id\":\"\(account)\",\"email\":\"\(account)@example.test\"}}")
            case "/api/businesses": return try reply(url, "[]")
            case "/api/expired": return try reply(url, "{}", status: 401)
            default: throw URLError(.unsupportedURL)
            }
        }
        func reply(_ url: URL, _ json: String, status: Int = 200) throws -> (Data, URLResponse) {
            (Data(json.utf8), try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)))
        }
        func waitForSuspension() async throws {
            for _ in 0..<100 {
                if suspended != nil { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTFail("Request did not reach the suspended transport")
            throw URLError(.timedOut)
        }
    }
    private func location() throws -> URL { try XCTUnwrap(URL(string: "https://\(UUID().uuidString).example.test")) }

    func testLateUnauthorizedCannotClearNextAccount() async throws {
        let url = try location(), backend = Backend()
        defer { try? SessionKeychain.save(nil, account: url.absoluteString) }
        let session = AuthSession(serviceURL: url, transport: backend.send)
        await session.signIn(email: "a@example.test", code: "123456")
        XCTAssertEqual(session.user?.id, "a")
        let old = Task { () throws -> Reply in try await session.request("api/slow") }
        try await backend.waitForSuspension()
        await session.signOut()
        await session.signIn(email: "b@example.test", code: "123456")
        backend.suspended?.resume(returning: try backend.reply(url, "{}", status: 401))
        do { _ = try await old.value; XCTFail("Stale response was accepted") }
        catch is CancellationError { }
        XCTAssertEqual(session.user?.id, "b")
        XCTAssertEqual(SessionKeychain.read(account: url.absoluteString), "b")
        XCTAssertNil(session.error)
    }

    func testCurrentUnauthorizedClearsSession() async throws {
        let url = try location(), backend = Backend()
        defer { try? SessionKeychain.save(nil, account: url.absoluteString) }
        let session = AuthSession(serviceURL: url, transport: backend.send)
        await session.signIn(email: "a@example.test", code: "123456")
        do { let _: Reply = try await session.request("api/expired"); XCTFail("Unauthorized response was accepted") }
        catch SessionError.expired { }
        XCTAssertNil(session.user)
        XCTAssertNil(SessionKeychain.read(account: url.absoluteString))
    }

    func testOfflineSignOutClearsKeychainAndCannotRestore() async throws {
        let url = try location(), backend = Backend()
        defer { try? SessionKeychain.save(nil, account: url.absoluteString) }
        let session = AuthSession(serviceURL: url, transport: backend.send)
        await session.signIn(email: "a@example.test", code: "123456")
        backend.offlineSignOut = true
        await session.signOut()
        XCTAssertNil(session.user)
        XCTAssertNil(SessionKeychain.read(account: url.absoluteString))
        XCTAssertTrue(session.error?.contains("could not be confirmed") == true)
        let restarted = AuthSession(serviceURL: url, transport: backend.send)
        await restarted.restore()
        XCTAssertNil(restarted.user)
    }

    func testDelayedSignOutFailureCannotAffectNextAccount() async throws {
        let url = try location(), backend = Backend()
        defer { try? SessionKeychain.save(nil, account: url.absoluteString) }
        let session = AuthSession(serviceURL: url, transport: backend.send)
        await session.signIn(email: "a@example.test", code: "123456")
        backend.holdSignOut = true
        let signOut = Task { await session.signOut() }
        try await backend.waitForSuspension()
        XCTAssertNil(session.user)
        XCTAssertNil(SessionKeychain.read(account: url.absoluteString))
        await session.signIn(email: "b@example.test", code: "123456")
        backend.suspended?.resume(throwing: URLError(.notConnectedToInternet))
        await signOut.value
        XCTAssertEqual(session.user?.id, "b")
        XCTAssertEqual(SessionKeychain.read(account: url.absoluteString), "b")
        XCTAssertNil(session.error)
    }
}
