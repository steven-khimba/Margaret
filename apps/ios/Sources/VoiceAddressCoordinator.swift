import Foundation

struct VoiceAddressRequest: Decodable, Sendable {
  let customer: String
  let eircode: String
  var valid: Bool {
    !customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && customer.count <= 160 && eircode.count <= 32
  }
}
struct VoiceAddressLookup: Sendable {
  let id: String
  let request: VoiceAddressRequest
}

/// Results belong only to this call and tool item. Nothing is cached across customers or sessions.
@MainActor final class VoiceAddressCoordinator {
  private let resolver: EircodeLookup
  private let transport: any VoiceTransport
  private let display: CallEircodeState
  private var task: Task<Void, Never>?
  private var seen: Set<String> = []
  private var closed = false
  private var attempts = 0
  init(
    transport: any VoiceTransport, resolver: EircodeLookup = EircodeLookup(),
    display: CallEircodeState = CallEircodeState()
  ) {
    self.transport = transport
    self.resolver = resolver
    self.display = display
  }
  func receive(_ lookup: VoiceAddressLookup) {
    guard !closed, seen.insert(lookup.id).inserted else { return }
    guard task == nil else {
      reply(lookup, status: "lookup_busy")
      return
    }
    guard attempts < 6 else {
      display.lookingUp(lookup, limited: true)
      reply(lookup, status: "lookup_limit_enter_address_manually")
      return
    }
    attempts += 1
    display.lookingUp(lookup)
    task = Task {
      defer { task = nil }
      do {
        let match = try await resolver.resolve(lookup.request.eircode)
        guard !closed, !Task.isCancelled else { return }
        display.finished(lookup, match: match)
        reply(lookup, status: "address_found_confirm_with_caller", match: match)
      } catch is CancellationError {} catch {
        guard !closed, !Task.isCancelled else { return }
        display.finished(lookup, match: nil)
        let status =
          (error as? AddressLookupError) == .invalidCode
          ? "invalid_eircode_ask_caller_to_repeat" : "no_address_found_ask_for_full_address"
        reply(lookup, status: status)
      }
    }
  }
  func close() {
    closed = true
    display.close()
    task?.cancel()
    task = nil
    seen.removeAll()
  }
  private func reply(_ lookup: VoiceAddressLookup, status: String, match: AddressMatch? = nil) {
    guard !closed else { return }
    do {
      try transport.toolResult(
        callID: lookup.id,
        output: VoiceToolOutput(
          status: status, customer: lookup.request.customer,
          eircode: match?.eircode, address: match?.address))
    } catch {
      // This read-only result cannot reach the caller. End the call instead of silently stalling it.
      transport.onEvent?(.failed)
    }
  }
}

extension VoiceWireEvent {
  var addressLookup: VoiceAddressLookup? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == "lookup_eircode",
      let callID = item.callID, !callID.isEmpty, callID.count <= 256,
      let arguments = item.arguments, arguments.utf8.count <= 4096,
      let request = try? JSONDecoder().decode(VoiceAddressRequest.self, from: Data(arguments.utf8)),
      request.valid
    else { return nil }
    return VoiceAddressLookup(id: callID, request: request)
  }
}
