import Foundation
import Observation

/// Ephemeral read-back for one call. Tool IDs correlate results; names never establish identity.
@MainActor @Observable final class CallEircodeState {
  enum Status: Equatable { case check, invalid, lookingUp, found, manual, limited }
  struct Item: Equatable {
    let callID: String
    let customer: String
    let eircode: String?
    var status: Status
    var address: String?
  }
  private(set) var item: Item?
  private var closed = false

  func checked(_ call: VoiceEircodeCheck, code: CheckedEircode?, limited: Bool) {
    guard !closed else { return }
    item = Item(
      callID: call.id, customer: call.request.customer, eircode: code?.eircode,
      status: limited ? .limited : code == nil ? .invalid : .check)
  }
  func lookingUp(_ call: VoiceAddressLookup, limited: Bool = false) {
    guard !closed else { return }
    let code = Eircode.normalize(call.request.eircode)
    item = Item(
      callID: call.id, customer: call.request.customer, eircode: code,
      status: limited ? .limited : code == nil ? .invalid : .lookingUp)
  }
  func finished(_ call: VoiceAddressLookup, match: AddressMatch?) {
    guard !closed, var current = item, current.callID == call.id else { return }
    if let match, match.eircode == current.eircode {
      current.status = .found
      current.address = match.address
    } else {
      current.status = current.eircode == nil ? .invalid : .manual
      current.address = nil
    }
    item = current
  }
  func clear() { item = nil }
  func close() {
    closed = true
    item = nil
  }
}
