import Foundation

struct VoiceJobDetails: Codable, Sendable, Equatable {
  let customer: String
  let title: String
  let site: String
  let trade: String
  var spokenConfirmation: Bool?
  var phone: String?
  var durationMinutes: Int?
  var scheduledAt: String?
  var timeZone: String?
  var valid: Bool {
    !customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && customer.count <= 160
      && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 200
      && site.count <= 500
      && (phone.map {
        $0.count <= 50 && (7...15).contains($0.filter { $0.isASCII && $0.isNumber }.count)
          && ($0.hasPrefix("+") || $0.hasPrefix("0"))
          && $0.range(of: #"^[+0-9 ().-]+$"#, options: .regularExpression) != nil
      } ?? true)
      && (durationMinutes.map { (1...1440).contains($0) } ?? true)
      && (scheduledAt.map { JobDate.parse($0) != nil && timeZone != nil } ?? true)
      && (timeZone.map { TimeZone(identifier: $0) != nil } ?? true)
      && ["painting", "plumbing", "tree_garden", "unspecified"].contains(trade)
  }
  var tradeLabel: String {
    switch trade {
    case "painting": "Painting"
    case "plumbing": "Plumbing"
    case "tree_garden": "Tree and garden"
    default: "Not specified"
    }
  }
}
struct VoiceJobProposal: Identifiable, Sendable {
  let id: String
  let details: VoiceJobDetails
  let operation = UUID().uuidString.lowercased()
}
struct VoiceJobSubmission: Encodable {
  let operation: String
  let confirmed = true
  let job: VoiceJobDetails
}
struct VoiceToolOutput: Encodable {
  let status: String
  var reviewKey: String?
  var askLayout: Bool?
  var vatMinor: Int?
  var jobID: String?
  var noteID: String?
  var note: VoiceNoteRecord?
  var customer: String?
  var eircode: String?
  var address: String?
  var weather: WeatherReport?
  var jobSearch: VoiceJobSearchResult?
  var readBack: String?
  var kind: CodeKind?
  var value: String?
  var captureID: String?
  enum CodingKeys: String, CodingKey {
    case reviewKey, askLayout, vatMinor, status, customer, eircode, address, weather, kind, value, note, jobSearch
    case captureID = "capture_id"
    case readBack = "read_back"
    case jobID = "job_id"
    case noteID = "note_id"
  }
}
struct VoiceToolResult: Encodable {
  let type = "response.item.create"
  let item: VoiceToolResultItem
  static func encoded(callID: String, output: VoiceToolOutput) throws -> Data {
    let encoder = JSONEncoder()
    let result = try encoder.encode(output)
    guard let text = String(data: result, encoding: .utf8) else { throw VoiceError.connection }
    return try encoder.encode(VoiceToolResult(item: .init(callID: callID, output: text)))
  }
}
struct VoiceToolResultItem: Encodable {
  let type = "function_call_output"
  let callID: String
  let output: String
  enum CodingKeys: String, CodingKey {
    case type, output
    case callID = "call_id"
  }
}

/// Only a completed function item is actionable. Argument deltas never trigger a save.
struct VoiceWireEvent: Decodable, Sendable {
  /// Startup echoes the resolved configuration, including instructions and tool schemas.
  /// Decode only the fields we use; keep tool/transcript events on their smaller bound.
  static func decode(_ data: Data, isBinary: Bool = false) -> Self? {
    guard !isBinary, data.count <= 524_288,
      let event = try? JSONDecoder().decode(Self.self, from: data),
      event.type == "session.started" || data.count <= 16_384
        || (data.count <= 32_768 && event.commercialCall != nil)
        || (data.count <= 131_072 && event.noteCall != nil)
    else { return nil }
    return event
  }
  let type: String
  let event: VoiceWireNested?
  var eventID: String?
  var clientEventID: String?
  var delta: String?
  var startMs: Int?
  var endMs: Int?
  enum CodingKeys: String, CodingKey {
    case type, event, delta
    case eventID = "event_id"
    case clientEventID = "client_event_id"
    case startMs = "start_ms"
    case endMs = "end_ms"
  }
  var proposal: VoiceJobProposal? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == "prepare_job",
      let callID = item.callID, !callID.isEmpty, callID.count <= 256,
      let arguments = item.arguments, arguments.utf8.count <= 4096,
      let details = try? JSONDecoder().decode(VoiceJobDetails.self, from: Data(arguments.utf8)),
      details.valid
    else { return nil }
    return VoiceJobProposal(id: callID, details: details)
  }
}

struct VoiceWireNested: Decodable, Sendable {
  let type: String
  let item: VoiceWireItem?
}
struct VoiceWireItem: Decodable, Sendable {
  let type: String
  let callID: String?
  let name: String?
  let arguments: String?
  enum CodingKeys: String, CodingKey {
    case type, name, arguments
    case callID = "call_id"
  }
}
