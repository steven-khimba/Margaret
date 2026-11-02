import Foundation

@testable import Margaret

@MainActor enum WeatherFixtures {
  static let now = Date(timeIntervalSince1970: 1_793_613_600)
  static let address = "Leinster House, Kildare Street, Dublin 2, D02 XR20"
  static func query(date: Date? = nil) -> ForecastQuery {
    ForecastQuery(
      latitude: 53.341, longitude: -6.255,
      dateTime: JobDate.string(date ?? now.addingTimeInterval(5400)), timeZone: "Europe/Dublin")
  }
  static func forecast(
    _ query: ForecastQuery = query(), symbol: String = "partlycloudy_day", chance: Int? = nil
  ) -> JobForecast {
    let date = JobDate.parse(query.dateTime) ?? now
    let start = Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 3600) * 3600)
    return JobForecast(
      requestedAt: query.dateTime, timeZone: query.timeZone,
      latitude: ForecastArea.coordinate(query.latitude),
      longitude: ForecastArea.coordinate(query.longitude), periodStart: JobDate.string(start),
      periodEnd: JobDate.string(start.addingTimeInterval(3600)),
      updatedAt: JobDate.string(now), fetchedAt: JobDate.string(now),
      expiresAt: JobDate.string(now.addingTimeInterval(3600)),
      symbol: symbol, temperatureC: 12, windKmh: 18, precipitationMm: chance == nil ? 0 : 1.5,
      precipitationChance: chance,
      source: "MET Norway", sourceURL: "https://www.met.no/",
      licenceURL: "https://creativecommons.org/licenses/by/4.0/")
  }
  static func job(customer: String = "customer-a", date: Date? = nil, site: String = address) -> Job {
    Job(
      id: "weather-job", title: "Repair the patio", customer: "Public venue", site: site,
      status: "enquiry",
      customerID: customer, contextVersion: customer == "customer-a" ? 1 : 2, version: 1,
      scheduledAt: query(date: date).dateTime, timeZone: "Europe/Dublin")
  }
  static func lookup(symbol: String = "partlycloudy_day", chance: Int? = nil) -> WeatherLookup {
    WeatherLookup(
      locate: { address in WeatherPlace(address: address, latitude: 53.341, longitude: -6.255) },
      fetch: { forecast($0, symbol: symbol, chance: chance) }, now: { now })
  }
}
