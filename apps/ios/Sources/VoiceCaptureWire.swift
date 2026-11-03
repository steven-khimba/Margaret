import Foundation

struct VoiceInputFragment: Sendable {
  let id: String
  let text: String
  let startMs: Int
  let endMs: Int
}
struct VoiceCaptureBoundary: Sendable {
  let commandID: String
  let endMs: Int
}
struct VoiceCaptureRequest: Decodable, Sendable {
  let kind: CodeKind
  let customer: String
  var value: String?
  var confirmationRequired: Bool?
  var captureID: String?
  enum CodingKeys: String, CodingKey {
    case kind, customer, value
    case confirmationRequired = "confirmation_required"
    case captureID = "capture_id"
  }
}
struct VoiceCaptureCall: Sendable {
  let id: String
  let readback: Bool
  let request: VoiceCaptureRequest
}
extension VoiceWireEvent {
  var inputFragment: VoiceInputFragment? {
    type == "session.input_transcript.delta" ? transcriptFragment : nil
  }
  var assistantFragment: VoiceInputFragment? {
    type == "session.output_transcript.delta" ? transcriptFragment : nil
  }
  private var transcriptFragment: VoiceInputFragment? {
    guard let eventID, !eventID.isEmpty,
      eventID.count <= 256,
      let delta, !delta.isEmpty, delta.count <= 500, delta.utf8.count <= 2000,
      let startMs, let endMs, startMs >= 0, endMs >= startMs, endMs <= 3_600_000
    else { return nil }
    return VoiceInputFragment(id: eventID, text: delta, startMs: startMs, endMs: endMs)
  }
  var captureBoundary: VoiceCaptureBoundary? {
    guard type == "session.instructions.appended", let clientEventID,
      !clientEventID.isEmpty, clientEventID.count <= 256,
      let endMs, (0...3_600_000).contains(endMs)
    else { return nil }
    return VoiceCaptureBoundary(commandID: clientEventID, endMs: endMs)
  }
  var captureCall: VoiceCaptureCall? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call",
      ["begin_code_capture", "show_readback"].contains(item.name),
      let id = item.callID, !id.isEmpty, id.count <= 256,
      let arguments = item.arguments, arguments.utf8.count <= 4096,
      let request = try? JSONDecoder().decode(VoiceCaptureRequest.self, from: Data(arguments.utf8)),
      !request.customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      request.customer.count <= 160
    else { return nil }
    let readback = item.name == "show_readback"
    if readback {
      guard let value = request.value, !value.isEmpty, value.count <= 500, value.utf8.count <= 2000,
        request.confirmationRequired != nil, let captureID = request.captureID,
        !captureID.isEmpty, captureID.count <= 200
      else { return nil }
    }
    return VoiceCaptureCall(id: id, readback: readback, request: request)
  }
}
