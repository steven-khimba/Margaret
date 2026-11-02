import UIKit
import XCTest

@testable import Margaret

@MainActor final class WeatherWindowTests: XCTestCase {
  func testEveryPeriodIsCheckedAndEvenOnePercentRainSurvivesASunnyDay() async throws {
    var job = WeatherFixtures.job()
    job.durationMinutes = 480
    var requests: [String] = []
    var locations = 0
    let lookup = WeatherLookup(
      locate: { address in
        locations += 1
        return WeatherPlace(address: address, latitude: 53.341, longitude: -6.255)
      },
      fetch: { query in
        requests.append(query.dateTime)
        return WeatherFixtures.forecast(
          query, symbol: "clearsky_day", chance: requests.count == 5 ? 1 : nil)
      }, now: { WeatherFixtures.now })
    let report = try await lookup.window(for: job)
    XCTAssertEqual(locations, 1)
    XCTAssertEqual(requests.count, 9)  // Starts halfway through the first provider hour.
    XCTAssertTrue(report.complete)
    let spans = report.spans(for: job)
    XCTAssertEqual(spans.count, 3)
    XCTAssertEqual(spans.filter { $0.scene.precipitation }.count, 1)
    XCTAssertEqual(spans.reduce(0) { $0 + $1.fraction }, 1, accuracy: 0.001)
    XCTAssertTrue(report.accessibilitySummary(for: job).contains("1%"))
    XCTAssertTrue(report.accessibilitySummary(for: job).contains("probability unavailable"))
    for forecast in report.periods {
      if let asset = JobWeatherScene(forecast).asset {
        XCTAssertNotNil(UIImage(named: "meteocons-" + asset))
      }
    }
  }
  func testUnknownLaterConditionsCannotEraseKnownRain() async throws {
    var job = WeatherFixtures.job()
    job.durationMinutes = 480
    var requests = 0
    let lookup = WeatherLookup(
      locate: WeatherFixtures.lookup().locate,
      fetch: { query in
        requests += 1
        if requests > 2 { throw ForecastError.unavailable }
        return WeatherFixtures.forecast(query, symbol: "rain", chance: nil)
      }, now: { WeatherFixtures.now })
    let report = try await lookup.window(for: job)
    XCTAssertFalse(report.complete)
    XCTAssertEqual(report.periods.count, 2)
    XCTAssertTrue(report.spans(for: job).contains { $0.scene.precipitation })
    XCTAssertTrue(report.accessibilitySummary(for: job).contains("incomplete"))
  }
  func testDurationChangesInvalidateCacheAndUnknownDurationDoesNotInventADay() async throws {
    var job = WeatherFixtures.job()
    let store = JobWeatherStore(lookup: WeatherFixtures.lookup(symbol: "clearsky_day"))
    await store.load(job)
    let oldKey = JobWeatherKey(job)
    XCTAssertEqual(store.reports[oldKey]?.periods.count, 1)
    XCTAssertTrue(store.accessibilitySummary(for: job).contains("Duration not set"))
    job.durationMinutes = 600
    await store.load(job)
    XCTAssertNotEqual(oldKey, JobWeatherKey(job))
    XCTAssertNil(store.reports[oldKey])
    XCTAssertEqual(store.reports[JobWeatherKey(job)]?.periods.count, 11)
  }
  func testFractionalChanceDoesNotDisappearAfterLegacyPercentageRounding() {
    var forecast = WeatherFixtures.forecast(symbol: "clearsky_day", chance: 0)
    forecast.hasPrecipitationChance = true
    XCTAssertTrue(JobWeatherScene(forecast).precipitation)
    XCTAssertTrue(forecast.summary.contains("<1%"))
  }
  func testAllMeteoconsConditionsAndUnknownMarksExist() {
    for symbol in [
      "clearsky_day", "clearsky_night", "partlycloudy_day", "partlycloudy_night", "cloudy", "fog",
      "rain", "sleet", "snow", "rainandthunder"
    ] {
      let scene = JobWeatherScene(WeatherFixtures.forecast(symbol: symbol))
      if let asset = scene.asset { XCTAssertNotNil(UIImage(named: "meteocons-" + asset), asset) }
    }
    XCTAssertNotNil(UIImage(systemName: "questionmark.circle"))
    XCTAssertNotNil(UIImage(systemName: "clock.badge.questionmark"))
    XCTAssertEqual(JobWeatherScene(WeatherFixtures.forecast(symbol: "unknown")).sky, .unknown)
  }
  func testJobInProgressStillChecksRemainingHours() async throws {
    var job = WeatherFixtures.job(date: WeatherFixtures.now.addingTimeInterval(-7200))
    job.durationMinutes = 480
    let report = try await WeatherFixtures.lookup(symbol: "rain", chance: 20).window(for: job)
    XCTAssertEqual(report.forecast.requestedAt, JobDate.string(WeatherFixtures.now))
    XCTAssertTrue(report.complete)
    XCTAssertEqual(report.periods.count, 6)
    XCTAssertEqual(report.spans(for: job).reduce(0) { $0 + $1.fraction }, 1, accuracy: 0.001)
    XCTAssertTrue(report.accessibilitySummary(for: job).contains("remaining job"))
  }
}
