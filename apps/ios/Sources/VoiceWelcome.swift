import Foundation

/// Sent once after session.started with microphone audio active. Acceptance is not proof of playback.
struct VoiceWelcome: Encodable {
  let type = "session.commentary.append"
  let eventID = UUID().uuidString.lowercased()
  let content: String
  enum CodingKeys: String, CodingKey {
    case type, content
    case eventID = "event_id"
    case delegationID = "delegation_id"
  }
  func encode(to encoder: Encoder) throws {
    var fields = encoder.container(keyedBy: CodingKeys.self)
    try fields.encode(type, forKey: .type)
    try fields.encode(eventID, forKey: .eventID)
    try fields.encodeNil(forKey: .delegationID)
    try fields.encode(content, forKey: .content)
  }
}
extension NativeVoiceTransport {
  func welcome(_ instruction: String) throws {
    try sendCaptureEvent(JSONEncoder().encode(VoiceWelcome(content: instruction)))
  }
}
