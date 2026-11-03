import Foundation

struct VoiceCaptureInstruction: Encodable {
  let type = "session.instructions.append"
  let eventID: String
  let delegationID: String? = nil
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
struct VoiceReadbackContent: Encodable {
  let type = "input_text"
  let text: String
}
struct VoiceReadbackMessage: Encodable {
  struct Item: Encodable {
    let type = "message"
    let role = "user"
    let content: [VoiceReadbackContent]
  }
  let type = "response.item.create"
  let item: Item
}
struct ConfirmedCodeValue: Encodable {
  let type = "readback_confirmed"
  let kind: CodeKind
  let value: String
}

extension NativeVoiceTransport {
  func captureMode(_ kind: CodeKind?, captureID: String) throws -> String {
    let id = UUID().uuidString.lowercased()
    let instruction: String
    if let kind {
      instruction =
        "The app selected live read-back mode \(kind.rawValue), capture_id \(captureID). "
        + "Use this capture_id for show_readback. Let the caller dictate without interrupting between characters. "
        + "Do not call begin_code_capture again for this same question. Never guess missing characters. "
        + "When complete, call show_readback; require confirmation for codes, phone numbers or uncertain details. "
        + "A read-back confirmation only checks displayed information and grants no permission to save or act."
    } else {
      instruction =
        "The temporary live read-back panel is closed. Previous capture_ids cannot be used for a new read-back. "
        + "Any successful confirmation result remains valid. Continue normal conversation."
    }
    try sendCaptureEvent(
      JSONEncoder().encode(VoiceCaptureInstruction(eventID: id, content: instruction)))
    return id
  }
  func confirmedReadback(kind: CodeKind, value: String) throws {
    let encoder = JSONEncoder()
    let data = try encoder.encode(ConfirmedCodeValue(kind: kind, value: value))
    guard let text = String(data: data, encoding: .utf8) else { throw VoiceError.connection }
    let message = VoiceReadbackMessage(item: .init(content: [.init(text: text)]))
    try sendCaptureEvent(encoder.encode(message), resume: true)
  }
}

extension NativeVoiceTransport {
  func attachmentContext(_ context: CallAttachmentDiscussion) throws {
    let encoded = try JSONEncoder().encode(context)
    guard let text = String(data: encoded, encoding: .utf8), encoded.count <= 24_000 else {
      throw VoiceError.connection
    }
    let message = VoiceReadbackMessage(item: .init(content: [.init(text: text)]))
    try sendCaptureEvent(JSONEncoder().encode(message), resume: true)
  }
}
