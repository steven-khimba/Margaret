import Foundation
import CryptoKit
import XCTest
import UIKit

@testable import Margaret

@MainActor enum WeatherFixtures {
  static func artwork(_ query: WeatherArtworkQuery) async throws -> WeatherArtwork {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let body = try encoder.encode(query)
    let name = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
    let bundle = Bundle(for: WeatherVisualTests.self)
    let recording = ProcessInfo.processInfo.environment["MARGARET_RECORD_WEATHER"] == "1"
    if !recording, let file = bundle.url(forResource: name, withExtension: "json") {
      return try JSONDecoder().decode(WeatherArtwork.self, from: Data(contentsOf: file))
    }
    if !recording, let reference = try artworkReference(query, bundle: bundle, encoder: encoder) {
      return reference
    }
    // Recording a new visual size uses the real shared renderer, with synthetic weather only.
    let url = try XCTUnwrap(URL(string: "http://127.0.0.1:18902/weather"))
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.httpBody = body
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    do {
      let (data, response) = try await URLSession.shared.data(for: request)
      XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
      return try JSONDecoder().decode(WeatherArtwork.self, from: data)
    } catch is CancellationError {
      throw CancellationError()
    } catch let error as URLError where error.code == .cancelled {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()
      XCTFail("Missing artwork fixture. Record it with npx tsx scripts/preview-weather.ts before this visual test.")
      throw error
    }
  }
  private struct ArtworkSignature: Encodable {
    let appearance: String
    let startsAt: String
    let endsAt: String
    let periods: [WeatherArtworkQuery.Period]
  }
  private static func artworkReference(
    _ query: WeatherArtworkQuery, bundle: Bundle, encoder: JSONEncoder
  ) throws -> WeatherArtwork? {
    guard let catalogURL = bundle.url(forResource: "weather-artwork-catalog", withExtension: "json")
    else { return nil }
    let catalog = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: catalogURL))
    let signature = ArtworkSignature(
      appearance: query.appearance, startsAt: query.startsAt, endsAt: query.endsAt,
      periods: query.periods)
    let key = SHA256.hash(data: try encoder.encode(signature))
      .map { String(format: "%02x", $0) }.joined()
    guard let name = catalog[key], let file = bundle.url(forResource: name, withExtension: "json")
    else { return nil }
    let reference = try JSONDecoder().decode(WeatherArtwork.self, from: Data(contentsOf: file))
    let data = try XCTUnwrap(Data(base64Encoded: reference.data))
    let image = try XCTUnwrap(UIImage(data: data))
    let size = CGSize(width: query.width, height: query.height)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    // Portable layout fixtures resize the server-produced reference only in tests.
    let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
    let png = try XCTUnwrap(resized.pngData())
    return WeatherArtwork(
      version: 1, contentType: "image/png", width: query.width, height: query.height,
      data: png.base64EncodedString())
  }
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
      latitude: ForecastArea.point(latitude: query.latitude, longitude: query.longitude).latitude,
      longitude: ForecastArea.point(latitude: query.latitude, longitude: query.longitude).longitude,
      periodStart: JobDate.string(start),
      periodEnd: JobDate.string(start.addingTimeInterval(3600)),
      updatedAt: JobDate.string(now), fetchedAt: JobDate.string(now),
      expiresAt: JobDate.string(now.addingTimeInterval(3600)),
      symbol: symbol, temperatureC: 12, windKmh: 18, precipitationMm: symbol.contains("rain") ? 1.5 : 0,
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
