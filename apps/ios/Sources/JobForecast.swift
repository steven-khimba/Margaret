import Foundation

struct WeatherPlace: Sendable, Equatable {
  let address: String
  let latitude: Double
  let longitude: Double
}
enum JobDate {
  static func parse(_ text: String?) -> Date? {
    guard let text else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
  }
  static func string(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
  static func label(_ date: Date, zone: String) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    formatter.timeZone = TimeZone(identifier: zone)
    return formatter.string(from: date)
  }
}
enum ForecastArea {
  static func point(latitude: Double, longitude: Double) -> (latitude: Double, longitude: Double) {
    let latitude = floor(latitude * 100 / 9 + 0.5) * 0.09
    let columns = max(1, floor(40030.2 * cos(latitude * .pi / 180) / 10 + 0.5))
    let point = floor(longitude * columns / 360 + 0.5) * 360 / columns
    let longitude = ((point + 180).truncatingRemainder(dividingBy: 360) + 360)
      .truncatingRemainder(dividingBy: 360) - 180
    return (floor(latitude * 10000 + 0.5) / 10000, floor(longitude * 10000 + 0.5) / 10000)
  }
}
struct JobForecast: Codable, Sendable {
  let requestedAt: String
  let timeZone: String
  let latitude: Double
  let longitude: Double
  let periodStart: String
  let periodEnd: String
  let updatedAt: String
  let fetchedAt: String
  let expiresAt: String
  let symbol: String
  let temperatureC: Double
  let windKmh: Double
  let precipitationMm: Double?
  let precipitationChance: Int?
  let source: String
  let sourceURL: String
  let licenceURL: String
  var hasPrecipitationChance: Bool?
  var valid: Bool {
    guard let requested = JobDate.parse(requestedAt), let start = JobDate.parse(periodStart),
      let end = JobDate.parse(periodEnd), JobDate.parse(updatedAt) != nil,
      JobDate.parse(fetchedAt) != nil, JobDate.parse(expiresAt) != nil
    else { return false }
    return requested >= start && requested < end && end.timeIntervalSince(start) <= 43_200
      && latitude.isFinite && abs(latitude) <= 90 && longitude.isFinite && abs(longitude) <= 180
      && temperatureC.isFinite && abs(temperatureC) <= 100 && windKmh.isFinite
      && (0...720).contains(windKmh)
      && (precipitationMm.map { $0.isFinite && $0 >= 0 } ?? true)
      && (precipitationChance.map { (0...100).contains($0) } ?? true)
      && TimeZone(identifier: timeZone) != nil && !symbol.isEmpty && symbol.count <= 80
      && source == "MET Norway" && sourceURL == "https://www.met.no/"
      && licenceURL == "https://creativecommons.org/licenses/by/4.0/"
  }
  var condition: String { WeatherCondition(symbol: symbol).label }
  var icon: String { WeatherCondition(symbol: symbol).icon }
  var summary: String {
    condition + " · " + String(Int(temperatureC.rounded())) + "°"
      + (precipitationChance.map {
        " · " + ($0 == 0 && hasPrecipitationChance == true ? "<1" : String($0)) + "% chance of precipitation"
      } ?? "")
  }
}
struct WeatherCondition {
  let symbol: String
  private var code: String { symbol.components(separatedBy: "_").first ?? "" }
  var label: String {
    if code.contains("thunder") { return "Thunderstorms possible" }
    if code.contains("sleet") { return "Sleet" }
    if code.contains("snow") { return "Snow" }
    if code.contains("heavyrain") { return "Heavy rain" }
    if code.contains("rain") { return "Rain" }
    switch code {
    case "clearsky": return "Clear"
    case "fair": return "Mostly clear"
    case "partlycloudy": return "Partly cloudy"
    case "cloudy": return "Cloudy"
    case "fog": return "Fog"
    default: return "Conditions unavailable"
    }
  }
  var icon: String {
    if code.contains("thunder") { return "cloud.bolt.rain" }
    if code.contains("sleet") { return "cloud.sleet" }
    if code.contains("snow") { return "cloud.snow" }
    if code.contains("heavyrain") { return "cloud.heavyrain" }
    if code.contains("rain") { return "cloud.rain" }
    let night = symbol.hasSuffix("_night")
    switch code {
    case "clearsky": return night ? "moon.stars" : "sun.max"
    case "fair", "partlycloudy": return night ? "cloud.moon" : "cloud.sun"
    case "cloudy": return "cloud"
    case "fog": return "cloud.fog"
    default: return "questionmark.circle"
    }
  }
}
struct ForecastQuery: Encodable {
  let latitude: Double
  let longitude: Double
  let dateTime: String
  let timeZone: String
  let areaGrid = "10km-v1"
}
struct WeatherReport: Codable, Sendable {
  let location: String
  let forecast: JobForecast
  var following: [JobForecast] = []
  var complete = true
  var periods: [JobForecast] { [forecast] + following }
}
enum ForecastError: LocalizedError {
  case missing, past, tooFar, unavailable, location
  var errorDescription: String? {
    switch self {
    case .missing: "Add a date, time and address to see the forecast."
    case .past: "This planned time has passed."
    case .tooFar: "Forecast available closer to the date."
    case .unavailable: "Forecast unavailable. Try again later."
    case .location: "The address couldn’t be located. Check its Eircode or full address."
    }
  }
}

@MainActor struct WeatherLookup {
  var locate: (String) async throws -> WeatherPlace = { try await EircodeLookup().weatherPlace($0) }
  let fetch: (ForecastQuery) async throws -> JobForecast
  var now: () -> Date = Date.init
  func get(address: String, at date: Date, zone: String) async throws -> WeatherReport {
    guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, address.count <= 500,
      TimeZone(identifier: zone) != nil
    else { throw ForecastError.missing }
    guard date >= now().addingTimeInterval(-900) else { throw ForecastError.past }
    guard date <= now().addingTimeInterval(10 * 86_400) else { throw ForecastError.tooFar }
    try Task.checkCancellation()
    let place = try await locate(address)
    try Task.checkCancellation()
    guard place.latitude.isFinite, abs(place.latitude) <= 90,
      place.longitude.isFinite, abs(place.longitude) <= 180,
      !place.address.isEmpty, place.address.count <= 500
    else { throw ForecastError.location }
    return WeatherReport(
      location: place.address, forecast: try await forecast(at: date, zone: zone, place: place))
  }
  func forecast(at date: Date, zone: String, place: WeatherPlace) async throws -> JobForecast {
    let area = ForecastArea.point(latitude: place.latitude, longitude: place.longitude)
    let forecast = try await fetch(
      ForecastQuery(
        latitude: place.latitude, longitude: place.longitude,
        dateTime: JobDate.string(date), timeZone: zone))
    try Task.checkCancellation()
    guard forecast.valid, let requested = JobDate.parse(forecast.requestedAt),
      abs(requested.timeIntervalSince(date)) < 1,
      forecast.timeZone == zone,
      abs(forecast.latitude - area.latitude) < 0.001,
      abs(forecast.longitude - area.longitude) < 0.001
    else { throw ForecastError.unavailable }
    return forecast
  }
}
