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
  func layoutOutcome(_ status: String) throws {
    let message = VoiceCaptureInstruction(eventID: UUID().uuidString,
      content: "The app completed the layout review with status: " + status + ". Use only this verified outcome.")
    try sendCaptureEvent(JSONEncoder().encode(message))
  }
  func pdfVisible(_ key: String, askLayout: Bool, vatMinor: Int) throws {
    // App-generated identifiers only. A replacement or retried PDF gets a new review key.
    let text = "draft_saved_pdf_displayed reviewKey: " + key + " askLayout: " + String(askLayout)
      + " vatMinor: " + String(vatMinor)
    let message = VoiceReadbackMessage(item: .init(content: [.init(text: text)]))
    try sendCaptureEvent(JSONEncoder().encode(message), resume: true)
  }
}

struct VoiceDraftRevision: Sendable {
  let id: String
  let key: String
  let lineNumber: Int
  var description: String?
  var quantity: String?
  var unitPrice: String?
  var requiresVat: Bool?

  func apply(to original: DocumentWrite) -> DocumentWrite? {
    guard (1...20).contains(lineNumber), original.lines.indices.contains(lineNumber - 1),
      description != nil || quantity != nil || unitPrice != nil || requiresVat == true else { return nil }
    var input = original
    let index = lineNumber - 1
    var line = input.lines[index]
    if let description { line.description = description }
    if let quantity { line.quantity = quantity }
    if let unitPrice { line.unitPrice = unitPrice }
    guard VoiceDocumentLine(description: line.description, quantity: line.quantity, unitPrice: line.unitPrice).valid,
      line != input.lines[index] || (requiresVat == true && line.taxBps == 0) else { return nil }
    input.lines[index] = line
    return input
  }
}
extension VoiceWireEvent {
  var draftRevision: VoiceDraftRevision? {
    struct Arguments: Decodable {
      let reviewKey: String
      let lineNumber: Int
      let description: String?
      let quantity: String?
      let unitPrice: String?
      let requiresVat: Bool?
    }
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == "revise_draft_line",
      let id = item.callID, !id.isEmpty, id.count <= 256,
      let raw = item.arguments, raw.utf8.count <= 4096,
      let args = try? JSONDecoder().decode(Arguments.self, from: Data(raw.utf8)),
      !args.reviewKey.isEmpty, args.reviewKey.count <= 128 else { return nil }
    return .init(id: id, key: args.reviewKey, lineNumber: args.lineNumber,
      description: args.description, quantity: args.quantity, unitPrice: args.unitPrice, requiresVat: args.requiresVat)
  }
}
