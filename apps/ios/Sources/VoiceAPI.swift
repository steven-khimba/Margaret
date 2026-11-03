import Foundation

struct VoiceAvailability: Decodable { let available: Bool }
struct VoiceAnswer: Decodable {
  let operation: String
  let sdp: String
  let expiresAt: Double
  var welcome: String?
}
struct VoiceEnded: Decodable { let ended: Bool }
struct VoiceOffer: Encodable {
  let operation: String
  let sdp: String
  var context = LearningSelection()
  var excludeLearning = false
  let addressLookup = true
  let weatherLookup = true
  let spokenEircode = true
  let codeCapture = true
  var commercialDocuments = false
  let noteManagement = true
  let jobSearch = true
  let jobContinuity = true
  let spokenReview = true
  let draftRevision = true
  let callReliability = true
  let endCall = true
  var automaticDocumentDrafts = false
}
struct VoiceServiceFailure: Decodable, LocalizedError {
  let error: String
  var errorDescription: String? { error }
}

/// Credentials are captured at call start, so late cleanup cannot target another account.
@MainActor struct VoiceAPI {
  var context = LearningSelection()
  var excludeLearning = false
  var documents: DocumentAPI?
  var documentOwner = false
  let send: (String, String, (any Encodable)?) async throws -> Data
  func available() async throws -> Bool {
    try await JSONDecoder().decode(VoiceAvailability.self, from: send("api/voice", "GET", nil))
      .available
  }
  func connect(operation: String, sdp: String) async throws -> VoiceAnswer {
    let answer = try await JSONDecoder().decode(
      VoiceAnswer.self,
      from: send(
        "api/voice/sessions", "POST",
        VoiceOffer(
          operation: operation, sdp: sdp, context: context, excludeLearning: excludeLearning,
          commercialDocuments: documents != nil, automaticDocumentDrafts: documents != nil)))
    if let welcome = answer.welcome,
      welcome.isEmpty || welcome.count > 1024 || welcome.utf8.count > 4096 {
      throw VoiceError.connection
    }
    return answer
  }
  func saveJob(_ proposal: VoiceJobProposal) async throws -> Job {
    var details = proposal.details
    details.spokenConfirmation = nil
    return try await JSONDecoder().decode(
      Job.self,
      from: send(
        "api/voice/jobs", "POST",
        VoiceJobSubmission(operation: proposal.operation, job: details)))
  }
  func searchJobs(_ request: VoiceJobSearchRequest) async throws -> VoiceJobSearchResult {
    try await JSONDecoder().decode(
      VoiceJobSearchResult.self,
      from: send("api/voice/jobs/search", "POST", request))
  }
  func weather(_ query: ForecastQuery) async throws -> JobForecast {
    try await JSONDecoder().decode(JobForecast.self, from: send("api/weather", "POST", query))
  }
  func weatherArtwork(_ query: WeatherArtworkQuery) async throws -> WeatherArtwork {
    try await JSONDecoder().decode(
      WeatherArtwork.self, from: send("api/weather/background", "POST", query))
  }
  func end(operation: String) async throws -> Bool {
    try await JSONDecoder().decode(
      VoiceEnded.self, from: send("api/voice/sessions/\(operation)/end", "POST", nil)
    ).ended
  }
}

enum VoiceError: LocalizedError {
  case unavailable, microphone, connection, ended, unconfirmed
  var errorDescription: String? {
    switch self {
    case .unavailable:
      "Calling Margaret isn’t set up yet. Your jobs and written notes are available."
    case .microphone:
      "Microphone access is off. Enable it for Margaret in iPhone Settings to make a call."
    case .connection: "The call couldn’t connect. Check your connection and try again."
    case .ended: "The call ended. You can call Margaret again."
    case .unconfirmed: "The microphone is off. The server disconnect couldn’t be confirmed."
    }
  }
}
