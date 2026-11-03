import Foundation

extension VoiceWireEvent {
  var endCallID: String? { emptyFunctionID("end_call") }
  var endCaptureID: String? { emptyFunctionID("end_code_capture") }
  private func emptyFunctionID(_ name: String) -> String? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == name,
      let callID = item.callID, !callID.isEmpty, callID.count <= 256,
      let arguments = item.arguments, arguments.utf8.count <= 256,
      let fields = try? JSONDecoder().decode([String: String].self, from: Data(arguments.utf8)),
      fields.isEmpty
    else { return nil }
    return callID
  }
}
