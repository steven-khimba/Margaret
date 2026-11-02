import Foundation

struct VoiceEircodeRequest: Decodable, Sendable {
  let customer: String
  let spokenCode: String
  enum CodingKeys: String, CodingKey {
    case customer
    case spokenCode = "spoken_code"
  }
  var valid: Bool {
    !customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && customer.count <= 160
      && !spokenCode.isEmpty && spokenCode.count <= 160
  }
}
struct VoiceEircodeCheck: Sendable {
  let id: String
  let request: VoiceEircodeRequest
}

/// Read-only format checking: no provider lookup, identity matching, memory write or job mutation.
@MainActor final class VoiceEircodeCoordinator {
  private let transport: any VoiceTransport
  private let display: CallEircodeState
  private var seen: Set<String> = []
  private var closed = false
  init(transport: any VoiceTransport, display: CallEircodeState = CallEircodeState()) {
    self.transport = transport
    self.display = display
  }
  func receive(_ call: VoiceEircodeCheck) {
    guard !closed, seen.insert(call.id).inserted else { return }
    let checked = seen.count <= 20 ? SpokenEircode.check(call.request.spokenCode) : nil
    display.checked(call, code: checked, limited: seen.count > 20)
    let status =
      seen.count > 20
      ? "eircode_check_limit_enter_address_manually"
      : checked == nil
        ? "invalid_eircode_ask_to_repeat_seven_characters"
        : "eircode_format_valid_read_back_and_confirm_with_caller"
    do {
      try transport.toolResult(
        callID: call.id,
        output: VoiceToolOutput(
          status: status,
          customer: call.request.customer, eircode: checked?.eircode, readBack: checked?.readBack))
    } catch { transport.onEvent?(.failed) }
  }
  func close() {
    closed = true
    display.close()
    seen.removeAll()
  }
}
extension VoiceWireEvent {
  var eircodeCheck: VoiceEircodeCheck? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == "normalize_eircode",
      let id = item.callID, !id.isEmpty, id.count <= 256,
      let arguments = item.arguments, arguments.utf8.count <= 4096,
      let request = try? JSONDecoder().decode(VoiceEircodeRequest.self, from: Data(arguments.utf8)),
      request.valid
    else { return nil }
    return VoiceEircodeCheck(id: id, request: request)
  }
}
