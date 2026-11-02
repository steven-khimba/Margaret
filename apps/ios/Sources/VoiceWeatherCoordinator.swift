import Foundation

struct VoiceWeatherRequest: Decodable, Sendable {
  let customer: String
  let address: String
  let dateTime: String
  let timeZone: String
  var valid: Bool {
    !customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && customer.count <= 160
      && !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && address.count <= 500
      && !dateTime.isEmpty && dateTime.count <= 80 && !timeZone.isEmpty && timeZone.count <= 80
  }
}
struct VoiceWeatherCall: Sendable {
  let id: String
  let request: VoiceWeatherRequest
}
@MainActor final class VoiceWeatherCoordinator {
  private let lookup: WeatherLookup
  private let transport: any VoiceTransport
  private var task: Task<Void, Never>?
  private var closed = false
  private var seen: Set<String> = []
  private var attempts = 0
  init(transport: any VoiceTransport, lookup: WeatherLookup) {
    self.transport = transport
    self.lookup = lookup
  }
  func receive(_ call: VoiceWeatherCall) {
    guard !closed, seen.insert(call.id).inserted else { return }
    guard task == nil else {
      reply(call, status: "weather_lookup_busy")
      return
    }
    guard attempts < 6 else {
      reply(call, status: "weather_lookup_limit_reached")
      return
    }
    guard let date = JobDate.parse(call.request.dateTime) else {
      reply(call, status: "clarify_date_time")
      return
    }
    guard TimeZone(identifier: call.request.timeZone) != nil else {
      reply(call, status: "clarify_time_zone")
      return
    }
    attempts += 1
    task = Task {
      defer { task = nil }
      do {
        let report = try await lookup.get(
          address: call.request.address, at: date, zone: call.request.timeZone)
        guard !closed, !Task.isCancelled else { return }
        reply(call, status: "forecast_available_not_a_guarantee", report: report)
      } catch is CancellationError {} catch {
        guard !closed, !Task.isCancelled else { return }
        reply(
          call,
          status: (error as? ForecastError)?.localizedDescription
            ?? ForecastError.unavailable.localizedDescription)
      }
    }
  }
  func close() {
    closed = true
    task?.cancel()
    task = nil
    seen.removeAll()
  }
  private func reply(_ call: VoiceWeatherCall, status: String, report: WeatherReport? = nil) {
    guard !closed else { return }
    do {
      try transport.toolResult(
        callID: call.id,
        output: VoiceToolOutput(status: status, customer: call.request.customer, weather: report))
    } catch { transport.onEvent?(.failed) }
  }
}
extension VoiceWireEvent {
  var weatherCall: VoiceWeatherCall? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == "get_weather",
      let id = item.callID, !id.isEmpty, id.count <= 256,
      let arguments = item.arguments, arguments.utf8.count <= 4096,
      let request = try? JSONDecoder().decode(VoiceWeatherRequest.self, from: Data(arguments.utf8)),
      request.valid
    else { return nil }
    return VoiceWeatherCall(id: id, request: request)
  }
}
