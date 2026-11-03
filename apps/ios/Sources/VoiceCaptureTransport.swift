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
    let messages = try VoiceAttachmentMessages.encode(context)
    for (index, message) in messages.enumerated() {
      try sendCaptureEvent(message, resume: index == messages.count - 1)
    }
  }
}

/// Long confirmed notes are sent completely, within the existing per-message bound.
enum VoiceAttachmentMessages {
  static func encode(_ context: CallAttachmentDiscussion) throws -> [Data] {
    let whole = try message(context)
    if whole.count <= 24_000 { return [whole] }
    let scalars = context.noteText.unicodeScalars.map(String.init)
    var parts: [String] = []
    for offset in stride(from: 0, to: scalars.count, by: 1000) {
      parts.append(scalars[offset..<min(offset + 1000, scalars.count)].joined())
    }
    var header = context
    header.noteText = ""
    header.noteTextPartCount = parts.count
    var messages = try parts.enumerated().map { index, text in
      try message(NotePart(context: context.context, noteId: context.noteId,
        index: index, total: parts.count, noteText: text))
    }
    messages.append(try message(header))
    guard messages.allSatisfy({ $0.count <= 24_000 }) else { throw VoiceError.connection }
    return messages
  }
  private static func message(_ value: some Encodable) throws -> Data {
    let encoded = try JSONEncoder().encode(value)
    guard let text = String(data: encoded, encoding: .utf8) else { throw VoiceError.connection }
    return try JSONEncoder().encode(VoiceReadbackMessage(item: .init(content: [.init(text: text)])))
  }
  private struct NotePart: Encodable {
    let type = "saved_call_attachment_note"
    let context: LearningSelection
    let noteId: String
    let index: Int
    let total: Int
    let noteText: String
  }
}
