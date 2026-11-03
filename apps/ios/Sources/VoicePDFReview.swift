import Foundation

struct VoicePDFReview: Sendable {
  let id: String
  let key: String
  let keepLayout: Bool
}
extension VoiceWireEvent {
  var pdfReview: VoicePDFReview? {
    struct Arguments: Decodable { let reviewKey: String; let keepLayout: Bool }
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == "finish_pdf_review",
      let id = item.callID, !id.isEmpty, id.count <= 256,
      let raw = item.arguments, raw.utf8.count <= 512,
      let args = try? JSONDecoder().decode(Arguments.self, from: Data(raw.utf8)),
      !args.reviewKey.isEmpty, args.reviewKey.count <= 128 else { return nil }
    return VoicePDFReview(id: id, key: args.reviewKey, keepLayout: args.keepLayout)
  }
}

extension NativeVoiceTransport {
  func pdfVisible(_ key: String, askLayout: Bool) throws {
    // App-generated identifiers only. A replacement or retried PDF gets a new review key.
    let text = "draft_saved_pdf_displayed reviewKey: " + key + " askLayout: " + String(askLayout)
    let message = VoiceReadbackMessage(item: .init(content: [.init(text: text)]))
    try sendCaptureEvent(JSONEncoder().encode(message), resume: true)
  }
}
