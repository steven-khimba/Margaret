import AuthenticationServices
import Foundation
import Observation

struct GmailStatus: Decodable {
  let available: Bool
  let connected: Bool
  let email: String?
}
struct GmailAttempt: Decodable {
  let url: URL
  let state: String
}
struct GmailAcknowledgement: Decodable {
  let success: Bool
  private enum CodingKeys: String, CodingKey { case success = "ok" }
}

@MainActor struct GmailAPI {
  let baseURL: URL?
  let status: () async throws -> GmailStatus
  let start: () async throws -> GmailAttempt
  let cancel: (String) async throws -> GmailAcknowledgement
  let disconnect: () async throws -> GmailAcknowledgement
}

@MainActor @Observable final class GmailConnection {
  let owner: Bool
  let business: String
  private(set) var status: GmailStatus?
  private(set) var busy = false
  private(set) var verified = false
  private(set) var error: String?
  private(set) var notice: String?
  private let api: GmailAPI
  private let authorize: (URL) async throws -> URL
  private var pendingCancellation: String?

  init(
    api: GmailAPI, owner: Bool, business: String,
    authorize: @escaping (URL) async throws -> URL = { try await WebSignIn().open($0) }
  ) {
    self.api = api
    self.owner = owner
    self.business = business
    self.authorize = authorize
  }

  func refresh() async {
    guard owner, !busy else { return }
    busy = true
    error = nil
    defer { busy = false }
    do {
      try await cancelPending()
      try await load()
    } catch is CancellationError {
      status = nil
      verified = false
    } catch {
      verified = false
      self.error = "I couldn’t check the Gmail connection. Try again."
    }
  }

  private func load() async throws {
    status = try await api.status()
    verified = true
  }

  private func cancelPending() async throws {
    if let state = pendingCancellation {
      guard try await api.cancel(state).success else { throw SessionError.request }
      pendingCancellation = nil
    }
  }

  func connect() async {
    guard owner, !busy, verified, status?.available == true else { return }
    busy = true
    error = nil
    notice = nil
    var attempt: GmailAttempt?
    defer { busy = false }
    do {
      let started = try await api.start()
      attempt = started
      try validateLaunch(started)
      let callback = try await authorize(started.url)
      let result = try Self.result(callback, state: started.state)
      if result == "failed" { throw SessionError.request }
      try await load()
      if result == "cancelled" {
        notice = "Gmail connection cancelled."
      } else if status?.connected != true {
        throw SessionError.request
      }
    } catch {
      let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
      do {
        pendingCancellation = attempt?.state
        try await cancelPending()
        try await load()
        if cancelled {
          notice = "Gmail connection cancelled."
        } else {
          self.error = "Gmail couldn’t finish connecting. Check the account below, then try again."
        }
      } catch {
        verified = false
        self.error = "The connection could not be confirmed. Check connection before trying again."
      }
    }
  }

  func disconnect() async {
    guard owner, !busy, verified, status?.connected == true else { return }
    busy = true
    error = nil
    notice = nil
    defer { busy = false }
    do {
      guard try await api.disconnect().success else { throw SessionError.request }
      try await load()
      if status?.connected == true { throw SessionError.request }
    } catch {
      verified = false
      self.error =
        "I couldn’t confirm that Gmail was disconnected. Check connection to see its current status."
    }
  }

  private func validateLaunch(_ attempt: GmailAttempt) throws {
    guard let base = api.baseURL,
      attempt.url.scheme == base.scheme, attempt.url.host == base.host,
      attempt.url.port == base.port, attempt.url.user == nil, attempt.url.password == nil,
      attempt.url.path == "/oauth/google/start",
      (40...160).contains(attempt.state.count),
      URLComponents(url: attempt.url, resolvingAgainstBaseURL: false)?.queryItems
        == [URLQueryItem(name: "state", value: attempt.state)]
    else { throw SessionError.request }
  }

  static func result(_ callback: URL, state: String) throws -> String {
    let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
    guard callback.scheme == "ie.margaret.app", callback.host == "gmail",
      callback.path.isEmpty, callback.user == nil, callback.password == nil,
      items.filter({ $0.name == "state" }).count == 1,
      items.first(where: { $0.name == "state" })?.value == state,
      items.filter({ $0.name == "result" }).count == 1,
      let result = items.first(where: { $0.name == "result" })?.value,
      ["connected", "cancelled", "failed"].contains(result)
    else { throw SessionError.expired }
    return result
  }
}
