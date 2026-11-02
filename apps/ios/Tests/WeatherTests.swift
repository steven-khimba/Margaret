import UIKit
import XCTest

@testable import Margaret

@MainActor final class WeatherTests: XCTestCase {
  func testPublishedWeatherVocabularyIsBundledAndPreservesMixedThunderConditions() {
    XCTAssertEqual(WeatherSymbol.all.count, 83)
    for (code, metadata) in WeatherSymbol.all {
      let condition = WeatherCondition(symbol: code)
      XCTAssertTrue(condition.label.contains(metadata.label))
      XCTAssertNotNil(UIImage(systemName: condition.icon), code)
      XCTAssertNotNil(JobWeatherScene(WeatherFixtures.forecast(symbol: code)).asset, code)
    }
    XCTAssertEqual(WeatherCondition(symbol: "sleetandthunder").label, "Sleet and thunder")
    XCTAssertEqual(WeatherCondition(symbol: "heavysnowandthunder").label, "Heavy snow and thunder")
    XCTAssertEqual(
      JobWeatherScene(WeatherFixtures.forecast(symbol: "sleetandthunder")).asset, "sleet")
    XCTAssertEqual(
      JobWeatherScene(WeatherFixtures.forecast(symbol: "snowandthunder")).asset, "snow")
    XCTAssertEqual(WeatherCondition(symbol: "rain_night").label, "Conditions unavailable")
    XCTAssertEqual(WeatherCondition(symbol: "newrain").icon, "questionmark.circle")
    XCTAssertEqual(
      WeatherCondition(symbol: "lightssleetshowersandthunder_polartwilight").label,
      "Light sleet showers and thunder in polar twilight")
  }
  func testConditionSymbolsAndUnknownProbabilityNeverBecomeACertainForecast() {
    let expected = [
      "clearsky_day": "sun.max", "clearsky_night": "moon.stars", "partlycloudy_night": "cloud.moon",
      "rain": "cloud.rain", "heavyrain": "cloud.heavyrain", "sleet": "cloud.sleet",
      "snow": "cloud.snow",
      "rainandthunder": "cloud.bolt.rain", "fog": "cloud.fog", "unknown": "questionmark.circle"
    ]
    for (symbol, icon) in expected {
      XCTAssertEqual(WeatherCondition(symbol: symbol).icon, icon)
      XCTAssertNotNil(UIImage(systemName: icon))
    }
    XCTAssertFalse(WeatherFixtures.forecast().summary.contains("%"))
    XCTAssertTrue(WeatherFixtures.forecast(chance: 0).summary.contains("0%"))
    XCTAssertTrue(WeatherFixtures.forecast(chance: 70).summary.contains("70%"))
  }
  func testFutureRangeIsCheckedBeforeLocationLookupAndServerResultsMustMatchExactTimeAndPlace()
    async throws {
    var locations = 0
    let lookup = WeatherLookup(
      locate: { address in
        locations += 1
        return WeatherPlace(address: address, latitude: 53.341, longitude: -6.255)
      }, fetch: { WeatherFixtures.forecast($0) }, now: { WeatherFixtures.now })
    for date in [
      WeatherFixtures.now.addingTimeInterval(-3600),
      WeatherFixtures.now.addingTimeInterval(11 * 86400)
    ] {
      do {
        _ = try await lookup.get(address: WeatherFixtures.address, at: date, zone: "Europe/Dublin")
        XCTFail("Invalid time accepted")
      } catch is ForecastError {}
    }
    XCTAssertEqual(locations, 0)
    let date = WeatherFixtures.now.addingTimeInterval(5400)
    let report = try await lookup.get(
      address: WeatherFixtures.address, at: date, zone: "Europe/Dublin")
    XCTAssertEqual(report.forecast.requestedAt, JobDate.string(date))
    let mismatched = WeatherLookup(
      locate: lookup.locate,
      fetch: { _ in
        WeatherFixtures.forecast(WeatherFixtures.query(date: date.addingTimeInterval(3600)))
      }, now: lookup.now)
    do {
      _ = try await mismatched.get(
        address: WeatherFixtures.address, at: date, zone: "Europe/Dublin")
      XCTFail("Different time accepted")
    } catch ForecastError.unavailable {}
  }
  func testAddressGeocodingUsesExactEircodeAndRejectsAmbiguousPlaces() async throws {
    let resolver = EircodeLookup(fetch: { _ in
      [
        AddressCandidate(
          address: WeatherFixtures.address, countryCode: "IE", latitude: 53.341, longitude: -6.255)
      ]
    })
    let located = try await resolver.weatherPlace("D02 XR20")
    XCTAssertEqual(located.latitude, 53.341)
    let ambiguous = EircodeLookup(fetch: { _ in
      [
        AddressCandidate(
          address: "Dublin, Ireland", countryCode: "IE", latitude: 53.3, longitude: -6.2),
        AddressCandidate(
          address: "Dublin, USA", countryCode: "US", latitude: 37.7, longitude: -121.9)
      ]
    })
    do {
      _ = try await ambiguous.weatherPlace("Dublin")
      XCTFail("Ambiguous location accepted")
    } catch ForecastError.location {}
  }
  func testChangedCustomerOrTimeCannotInheritAnInflightOrCachedForecast() async throws {
    var release: CheckedContinuation<JobForecast, Error>?
    let original = WeatherFixtures.job()
    let changed = WeatherFixtures.job(
      customer: "customer-b", date: WeatherFixtures.now.addingTimeInterval(7200))
    let lookup = WeatherLookup(
      locate: WeatherFixtures.lookup().locate,
      fetch: { query in
        if query.dateTime == original.scheduledAt {
          return try await withCheckedThrowingContinuation { release = $0 }
        }
        return WeatherFixtures.forecast(query)
      }, now: { WeatherFixtures.now })
    let store = JobWeatherStore(lookup: lookup)
    let first = Task { await store.load(original) }
    for _ in 0..<10 { await Task.yield() }
    await store.load(changed)
    try XCTUnwrap(release).resume(returning: WeatherFixtures.forecast())
    await first.value
    XCTAssertNil(store.reports[JobWeatherKey(original)])
    XCTAssertNotNil(store.reports[JobWeatherKey(changed)])
    XCTAssertTrue(store.loading.isEmpty)
    store.cancel()
    XCTAssertTrue(store.reports.isEmpty)
  }
  func testCancellationCannotClearANewerRequestForTheSameJob() async throws {
    var release: CheckedContinuation<JobForecast, Error>?
    var requests = 0
    let store = JobWeatherStore(
      lookup: WeatherLookup(
        locate: WeatherFixtures.lookup().locate,
        fetch: { query in
          requests += 1
          if requests == 1 { return try await withCheckedThrowingContinuation { release = $0 } }
          return WeatherFixtures.forecast(query)
        }, now: { WeatherFixtures.now }))
    let job = WeatherFixtures.job()
    let first = Task { await store.load(job) }
    for _ in 0..<10 { await Task.yield() }
    store.cancel()
    await store.load(job)
    try XCTUnwrap(release).resume(returning: WeatherFixtures.forecast())
    await first.value
    XCTAssertNotNil(store.reports[JobWeatherKey(job)])
    XCTAssertTrue(store.loading.isEmpty)
  }
  func testExpiredForecastReloadsAndDisappearsWhenTheJobTimePasses() async {
    var now = WeatherFixtures.now
    var requests = 0
    let job = WeatherFixtures.job()
    let key = JobWeatherKey(job)
    let store = JobWeatherStore(
      lookup: WeatherLookup(
        locate: WeatherFixtures.lookup().locate,
        fetch: { query in
          requests += 1
          return WeatherFixtures.forecast(query)
        }, now: { now }))
    await store.load(job)
    XCTAssertEqual(requests, 1)
    await store.load(job)
    XCTAssertEqual(requests, 1)
    now = now.addingTimeInterval(3601)
    await store.load(job)
    XCTAssertEqual(requests, 2)
    XCTAssertNotNil(store.reports[key])
    now = now.addingTimeInterval(3600)
    await store.refresh(job)
    XCTAssertNil(store.reports[key])
    XCTAssertEqual(store.errors[key], ForecastError.past.localizedDescription)
    XCTAssertEqual(requests, 2)
  }
  func testJobListBoundsRequestsAndCancelsQueuedLookups() async throws {
    var releases: [(ForecastQuery, CheckedContinuation<JobForecast, Error>)] = []
    let store = JobWeatherStore(
      lookup: WeatherLookup(
        locate: WeatherFixtures.lookup().locate,
        fetch: { query in
          try await withCheckedThrowingContinuation { releases.append((query, $0)) }
        }, now: { WeatherFixtures.now }))
    let tasks = (0..<6).map { index in
      Task {
        var job = WeatherFixtures.job()
        job = Job(
          id: "queued-job-\(index)", title: job.title, customer: job.customer, site: job.site,
          status: job.status, customerID: job.customerID, contextVersion: job.contextVersion,
          version: job.version, scheduledAt: job.scheduledAt, timeZone: job.timeZone)
        await store.load(job)
      }
    }
    for _ in 0..<100 where releases.count < 3 { await Task.yield() }
    XCTAssertEqual(releases.count, 3)
    let (firstQuery, first) = try XCTUnwrap(releases.first)
    first.resume(returning: WeatherFixtures.forecast(firstQuery))
    for _ in 0..<100 where releases.count < 4 { await Task.yield() }
    XCTAssertEqual(releases.count, 4)
    store.cancel()
    for (query, continuation) in releases.dropFirst() {
      continuation.resume(returning: WeatherFixtures.forecast(query))
    }
    for task in tasks { await task.value }
    XCTAssertEqual(releases.count, 4)
    XCTAssertTrue(store.reports.isEmpty)
    XCTAssertTrue(store.loading.isEmpty)
  }
}
