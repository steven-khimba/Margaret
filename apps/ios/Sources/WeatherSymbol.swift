import Foundation

/// Generated resource shares the exact MET vocabulary with the server renderer.
struct WeatherSymbol: Decodable, Sendable {
  enum Cloud: String, Decodable { case clear, fair, partlyCloudy, overcast, fog }
  enum Precipitation: String, Decodable { case none, rain, sleet, snow }
  enum Intensity: String, Decodable { case none, light, moderate, heavy }
  enum Light: String, Decodable { case constant, day, night, twilight }
  let code: String
  let label: String
  let cloud: Cloud
  let precipitation: Precipitation
  let intensity: Intensity
  let light: Light
  let showers: Bool
  let thunder: Bool

  static let all: [String: WeatherSymbol] = {
    guard let url = Bundle.main.url(forResource: "WeatherSymbols", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let symbols = try? JSONDecoder().decode([WeatherSymbol].self, from: data)
    else { return [:] }
    return Dictionary(symbols.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
  }()
}

struct WeatherCondition {
  let symbol: String
  private var condition: WeatherSymbol? { WeatherSymbol.all[symbol] }
  var label: String {
    guard let condition else { return "Conditions unavailable" }
    switch condition.light {
    case .night: return condition.label + " at night"
    case .twilight: return condition.label + " in polar twilight"
    default: return condition.label
    }
  }
  var icon: String {
    guard let condition else { return "questionmark.circle" }
    switch condition.precipitation {
    case .sleet: return "cloud.sleet"
    case .snow: return "cloud.snow"
    case .rain:
      if condition.thunder { return "cloud.bolt.rain" }
      return condition.intensity == .heavy ? "cloud.heavyrain" : "cloud.rain"
    case .none: break
    }
    switch condition.cloud {
    case .clear:
      if condition.light == .twilight { return "sun.horizon" }
      return condition.light == .night ? "moon.stars" : "sun.max"
    case .fair, .partlyCloudy:
      if condition.light == .twilight { return "cloud" }
      return condition.light == .night ? "cloud.moon" : "cloud.sun"
    case .overcast: return "cloud"
    case .fog: return "cloud.fog"
    }
  }
}
