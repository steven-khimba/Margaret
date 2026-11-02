import Foundation
import Observation

struct AuthUser: Decodable {
  let id: String
  let email: String
}
struct Business: Decodable, Identifiable {
  let id: String
  let name: String
  var role: String?
}
private struct SessionEnvelope: Decodable { let user: AuthUser }
private struct TokenEnvelope: Decodable { let token: String }
private struct CreatedBusiness: Decodable { let id: String }
private struct EmptyResponse: Decodable {}

@MainActor @Observable final class AuthSession {
  var user: AuthUser?
  var businesses: [Business] = []
  var businessID: String?
  var loading = true
  var busy = false
  private(set) var finishingSignIn = false
  var error: String?
  var codeSent = false
  private var token: String?
  private var generation = 0
  private var activity: UUID?
  private var saveRetryKeys: [URL: SaveRetryKeys] = [:]
  private let configuredURL: URL?
  private let transport: (URLRequest) async throws -> (Data, URLResponse)
  private let appleSignIn: @MainActor () async throws -> AppleIdentity
  init(
    serviceURL: URL? = nil,
    transport: @escaping (URLRequest) async throws -> (Data, URLResponse) = {
      try await URLSession.shared.data(for: $0)
    },
    appleSignIn: @escaping @MainActor () async throws -> AppleIdentity = {
      try await AppleSignIn().signIn()
    }
  ) {
    configuredURL = serviceURL
    self.transport = transport
    self.appleSignIn = appleSignIn
  }
  private let web = WebSignIn()
  var baseURL: URL? {
    if let configuredURL { return configuredURL }
    #if DEBUG
      if let raw = ProcessInfo.processInfo.environment["MARGARET_AUTH_URL"],
        let url = URL(string: raw), ["localhost", "127.0.0.1"].contains(url.host ?? "") {
        return url
      }
    #endif
    guard let raw = Bundle.main.object(forInfoDictionaryKey: "MargaretServiceURL") as? String,
      let url = URL(string: raw), url.scheme == "https", url.host != nil
    else { return nil }
    return url
  }
  func voiceAPI() -> VoiceAPI {
    let base = baseURL
    let credential = token
    let business = businessID
    let transport = self.transport
    return VoiceAPI(
      documents: documentAPI(),
      documentOwner: businesses.first { $0.id == businessID }?.role == "owner"
    ) { path, method, body in
      guard let base, let credential, let business else { throw VoiceError.unavailable }
      var request = URLRequest(url: base.appending(path: path))
      request.httpMethod = method
      request.httpShouldHandleCookies = false
      request.timeoutInterval = 35
      request.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
      request.setValue(business, forHTTPHeaderField: "X-Business-Id")
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      if let body { request.httpBody = try JSONEncoder().encode(body) }
      let (data, response) = try await transport(request)
      guard let response = response as? HTTPURLResponse else { throw VoiceError.connection }
      if let message = try? JSONDecoder().decode(VoiceServiceFailure.self, from: data),
        !(200..<300).contains(response.statusCode), message.error.count <= 240 {
        throw message
      }
      guard (200..<300).contains(response.statusCode) else { throw VoiceError.connection }
      return data
    }
  }
  func request<T: Decodable>(
    _ path: String, method: String = "GET", body: (any Encodable)? = nil,
    query: [URLQueryItem] = [], key: String? = nil
  )
    async throws -> T {
    guard let baseURL else { throw SessionError.unavailable }
    var request = URLRequest(url: try requestURL(baseURL, path: path, query: query))
    request.timeoutInterval = 35
    request.httpMethod = method
    request.httpShouldHandleCookies = false
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    if let businessID { request.setValue(businessID, forHTTPHeaderField: "X-Business-Id") }
    if let body {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      request.httpBody = try encoder.encode(body)
    }
    let operation = try prepareSave(path: path, method: method, body: request.httpBody, key: key)
    if let key = operation.key { request.setValue(key, forHTTPHeaderField: "Idempotency-Key") }
    let requestGeneration = generation
    let (data, response) = try await transport(request)
    // A late response from a signed-out account must not affect the next account.
    guard requestGeneration == generation else { throw CancellationError() }
    try validateResponse(response)
    let result = try JSONDecoder().decode(T.self, from: data)
    if let key = operation.key { try operation.keys?.confirmed(key) }
    return result
  }
  private func requestURL(_ base: URL, path: String, query: [URLQueryItem]) throws -> URL {
    guard
      var components = URLComponents(
        url: base.appending(path: path), resolvingAgainstBaseURL: false)
    else { throw SessionError.unavailable }
    if !query.isEmpty { components.queryItems = query }
    guard let url = components.url else { throw SessionError.unavailable }
    return url
  }
  private func clear() throws {
    generation += 1
    activity = nil
    busy = false
    finishingSignIn = false
    user = nil
    businesses = []
    businessID = nil
    token = nil
    codeSent = false
    if let baseURL { try SessionKeychain.save(nil, account: baseURL.absoluteString) }
  }
  func restore() async {
    defer { loading = false }
    guard let baseURL else { return }
    token = SessionKeychain.read(account: baseURL.absoluteString)
    guard token != nil else { return }
    await perform { try await self.refresh() }
  }
  private func refresh() async throws {
    let session: SessionEnvelope? = try await request("auth/session")
    guard let session else {
      try clear()
      throw SessionError.expired
    }
    user = session.user
    businesses = try await request("api/businesses")
    if businesses.count == 1 { businessID = businesses.first?.id }
  }
  func perform(_ action: () async throws -> Void) async {
    let operation = UUID()
    activity = operation
    busy = true
    error = nil
    defer {
      if activity == operation {
        busy = false
        activity = nil
      }
    }
    do { try await action() } catch is CancellationError {} catch {
      if activity == operation { self.error = error.localizedDescription }
    }
  }
  private func accept(_ session: TokenEnvelope) async throws {
    guard !session.token.isEmpty, let baseURL else { throw SessionError.expired }
    try SessionKeychain.save(session.token, account: baseURL.absoluteString)
    generation += 1
    let acceptedGeneration = generation
    finishingSignIn = true
    defer { if generation == acceptedGeneration { finishingSignIn = false } }
    token = session.token
    try await refresh()
  }
  func sendCode(email: String) async {
    await perform {
      let _: EmptyResponse = try await self.request(
        "auth/email-otp/send-verification-otp", method: "POST",
        body: ["email": email, "type": "sign-in"])
      self.codeSent = true
    }
  }
  func signIn(email: String, code: String) async {
    await perform {
      let result: TokenEnvelope = try await self.request(
        "auth/sign-in/email-otp", method: "POST", body: ["email": email, "otp": code])
      try await self.accept(result)
    }
  }
  func social(_ provider: String) async {
    guard !busy else { return }
    await perform {
      guard let base = self.baseURL else { throw SessionError.unavailable }
      let loginGeneration = self.generation
      if provider == "apple" {
        let identity = try await self.appleSignIn()
        guard loginGeneration == self.generation else { throw CancellationError() }
        let result: TokenEnvelope = try await self.request(
          "auth/sign-in/social", method: "POST", body: AppleSignInBody(idToken: identity))
        try await self.accept(result)
        return
      }
      let grant = try await self.web.signIn(base: base, provider: provider)
      guard loginGeneration == self.generation else { throw CancellationError() }
      let result: TokenEnvelope = try await self.request(
        "auth/native/exchange", method: "POST",
        body: ["code": grant.code, "verifier": grant.verifier])
      try await self.accept(result)
    }
  }
  func createBusiness(name: String, country: String) async {
    await perform {
      let result: CreatedBusiness = try await self.request(
        "api/businesses", method: "POST", body: ["name": name, "country": country])
      self.businessID = result.id
      self.businesses = try await self.request("api/businesses")
    }
  }
  func signOut() async {
    let previousToken = token
    let serviceURL = baseURL
    do { try clear() } catch {
      self.error = error.localizedDescription
      return
    }
    error = nil
    let signedOutGeneration = generation
    guard let previousToken, let serviceURL else { return }
    var request = URLRequest(url: serviceURL.appending(path: "auth/sign-out"))
    request.httpMethod = "POST"
    request.httpShouldHandleCookies = false
    request.timeoutInterval = 15
    request.setValue("Bearer \(previousToken)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data("{}".utf8)
    do {
      let (_, response) = try await transport(request)
      guard let response = response as? HTTPURLResponse,
        (200..<300).contains(response.statusCode) || response.statusCode == 401
      else { throw SessionError.request }
    } catch {
      if generation == signedOutGeneration {
        self.error = "Signed out on this device. Server sign-out could not be confirmed."
      }
    }
  }
  func retry() async { await perform { try await self.refresh() } }
}

extension AuthSession {
  func gmailAPI() -> GmailAPI {
    let expectedGeneration = generation
    let business = businessID
    let identity = user?.id
    func send<T: Decodable>(
      _ path: String, method: String = "GET", body: (any Encodable)? = nil
    ) async throws -> T {
      guard generation == expectedGeneration, businessID == business, user?.id == identity,
        business != nil, identity != nil
      else { throw CancellationError() }
      let result: T = try await request(path, method: method, body: body)
      guard generation == expectedGeneration, businessID == business, user?.id == identity
      else { throw CancellationError() }
      return result
    }
    return GmailAPI(
      baseURL: baseURL,
      status: { try await send("api/connections/google") },
      start: {
        try await send("api/connections/google/connect", method: "POST", body: ["client": "ios"])
      },
      cancel: { state in
        try await send("api/connections/google/attempt", method: "DELETE", body: ["state": state])
      },
      disconnect: { try await send("api/connections/google", method: "DELETE") })
  }

  func documentAPI() -> DocumentAPI {
    let base = baseURL
    let credential = token
    let business = businessID
    let identity = user?.id
    let currentGeneration = generation
    let transport = self.transport
    return DocumentAPI { [weak self] path, method, body, contentType, query in
      guard let self, self.generation == currentGeneration,
        self.businessID == business, self.user?.id == identity,
        let base, let credential, let business
      else { throw CancellationError() }
      var request = URLRequest(url: try self.requestURL(base, path: path, query: query))
      request.httpMethod = method
      request.httpShouldHandleCookies = false
      request.timeoutInterval = 60
      request.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
      request.setValue(business, forHTTPHeaderField: "X-Business-Id")
      request.setValue(contentType, forHTTPHeaderField: "Content-Type")
      request.httpBody = body
      let (data, response) = try await transport(request)
      guard self.generation == currentGeneration, self.businessID == business,
        self.user?.id == identity
      else { throw CancellationError() }
      guard let response = response as? HTTPURLResponse else { throw SessionError.request }
      if response.statusCode == 401 {
        try self.clear()
        self.error = SessionError.expired.localizedDescription
        throw SessionError.expired
      }
      guard (200..<300).contains(response.statusCode) else {
        if let failure = try? JSONDecoder().decode(VoiceServiceFailure.self, from: data),
          failure.error.count <= 240 {
          throw DocumentServiceFailure(status: response.statusCode, message: failure.error)
        }
        throw DocumentServiceFailure(
          status: response.statusCode, message: SessionError.request.localizedDescription)
      }
      return data
    }
  }
}

extension AuthSession {
  private func validateResponse(_ response: URLResponse) throws {
    guard let response = response as? HTTPURLResponse else { throw SessionError.request }
    if response.statusCode == 401 {
      try clear()
      error = SessionError.expired.localizedDescription
      throw SessionError.expired
    }
    if [400, 404, 409].contains(response.statusCode) {
      throw SaveRequestRejection(status: response.statusCode)
    }
    guard (200..<300).contains(response.statusCode) else { throw SessionError.request }
  }
  func existingSaveKey(path: String, body: some Encodable) throws -> String? {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try saveKeyStore().existingKey(path: path, body: encoder.encode(body))
  }
  func retireLegacySaveKey(_ operation: String) throws {
    try saveKeyStore().confirmed(operation)
  }
  private func saveKeyStore() throws -> SaveRetryKeys {
    guard let baseURL else { throw SessionError.unavailable }
    let scope = WorkspaceMemory.location(
      service: baseURL.absoluteString, user: user?.id ?? "", business: businessID ?? "")
    let file = scope.deletingLastPathComponent().appending(
      path: "save-keys-" + scope.lastPathComponent)
    let keys = try saveRetryKeys[file] ?? SaveRetryKeys(fileURL: file)
    saveRetryKeys[file] = keys
    return keys
  }
  private func prepareSave(path: String, method: String, body: Data?, key: String?) throws
    -> (key: String?, keys: SaveRetryKeys?) {
    guard key == nil, method == "POST",
      path == "api/jobs" || (path.hasPrefix("api/jobs/") && path.hasSuffix("/notes")),
      let body
    else { return (key, nil) }
    let keys = try saveKeyStore()
    return (try keys.key(path: path, body: body), keys)
  }
}
