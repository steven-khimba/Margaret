import Foundation

struct VoiceNoteDetails: Codable, Sendable {
  let action: String
  let noteId: String?
  let text: String
  var valid: Bool {
    ["add", "update", "archive"].contains(action) && text.utf16.count <= 10000
      && (noteId.map { !$0.isEmpty && $0.count <= 200 } ?? true)
      && (action != "add" || noteId == nil)
      && (action == "archive"
        ? text.isEmpty : !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }
}
struct VoiceNoteCall: Identifiable, Sendable {
  let id: String
  let details: VoiceNoteDetails?
}
struct VoiceNoteRecord: Codable, Identifiable {
  let id: String
  let body: String
  let version: Int
  let status: String
}
struct VoiceNoteChange: Encodable {
  let action: String
  let jobId: String
  let customerId: String
  let contextVersion: Int
  var noteId: String?
  var version: Int?
  var text: String?
  var excludeLearning: Bool?
}
struct VoiceNoteSubmission: Encodable {
  let operation: String
  let confirmed = true
  let change: VoiceNoteChange
}
extension VoiceWireEvent {
  var noteCall: VoiceNoteCall? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == "prepare_note",
      let id = item.callID, !id.isEmpty, id.count <= 256
    else { return nil }
    guard let arguments = item.arguments, arguments.utf8.count <= 70000,
      let details = try? JSONDecoder().decode(VoiceNoteDetails.self, from: Data(arguments.utf8)),
      details.valid
    else { return VoiceNoteCall(id: id, details: nil) }
    return VoiceNoteCall(id: id, details: details)
  }
}
