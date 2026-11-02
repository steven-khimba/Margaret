import XCTest
@testable import Margaret

@MainActor final class WeatherCacheTests: XCTestCase {
  private func directory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("weather-\(UUID().uuidString)")
  }
  func testForecastUsesDeviceReceiptTimeForExactlyThirtyMinutes() async {
    var now = WeatherFixtures.now
    var calls = 0
    let job = WeatherFixtures.job()
    let store = JobWeatherStore(lookup: WeatherLookup(
      locate: WeatherFixtures.lookup().locate,
      fetch: { query in
        calls += 1
        // Provider expiry is earlier than the device cache deadline.
        let original = WeatherFixtures.forecast(query)
        let data = try JSONEncoder().encode(original)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        let replacement = text.replacingOccurrences(
          of: "\"expiresAt\":\"\(original.expiresAt)\"",
          with: "\"expiresAt\":\"\(JobDate.string(WeatherFixtures.now.addingTimeInterval(60)))\"")
        return try JSONDecoder().decode(JobForecast.self, from: Data(replacement.utf8))
      }, now: { now }))
    await store.load(job)
    store.suspend()
    now = now.addingTimeInterval(1799)
    await store.load(job)
    XCTAssertEqual(calls, 1)
    XCTAssertNotNil(store.reports[JobWeatherKey(job)])
    now = now.addingTimeInterval(1)
    await store.load(job)
    XCTAssertEqual(calls, 2)
  }
  func testPartialForecastAndErrorsDoNotRetryOnEveryVisit() async {
    var now = WeatherFixtures.now
    var calls = 0
    var job = WeatherFixtures.job()
    job.durationMinutes = 480
    let store = JobWeatherStore(lookup: WeatherLookup(
      locate: WeatherFixtures.lookup().locate,
      fetch: { query in
        calls += 1
        if calls > 1 { throw ForecastError.unavailable }
        return WeatherFixtures.forecast(query, symbol: "rain", chance: 70)
      }, now: { now }))
    await store.load(job)
    XCTAssertEqual(store.reports[JobWeatherKey(job)]?.complete, false)
    now = now.addingTimeInterval(1799)
    for _ in 0..<4 { await store.load(job) }
    XCTAssertEqual(calls, 2)
    now = now.addingTimeInterval(1)
    await store.load(job)
    XCTAssertEqual(calls, 3)
    XCTAssertNil(store.reports[JobWeatherKey(job)])
    for _ in 0..<4 { await store.load(job) }
    XCTAssertEqual(calls, 3)
  }
  func testForecastAndArtworkSurviveRelaunchWithoutExtendingTheirExpiry() async throws {
    let folder = directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    var now = WeatherFixtures.now
    var forecasts = 0
    var images = 0
    let job = WeatherFixtures.job()
    let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "weather-artwork-example", withExtension: "json"))
    let artwork = try JSONDecoder().decode(WeatherArtwork.self, from: Data(contentsOf: file))
    let query = WeatherArtworkQuery(
      report: WeatherReport(location: WeatherFixtures.address, forecast: WeatherFixtures.forecast()),
      job: job, size: CGSize(width: 480, height: artwork.height), dark: false)
    func store() -> JobWeatherStore {
      JobWeatherStore(lookup: WeatherLookup(
        locate: WeatherFixtures.lookup().locate,
        fetch: { forecasts += 1; return WeatherFixtures.forecast($0) }, now: { now }),
        artwork: { _ in images += 1; return artwork }, cacheDirectory: folder)
    }
    let first = store()
    await first.load(job)
    _ = try await first.artwork(query)
    first.cancel()
    now = now.addingTimeInterval(1799)
    let relaunched = store()
    await relaunched.load(job)
    _ = try await relaunched.artwork(query)
    XCTAssertEqual(forecasts, 1)
    XCTAssertEqual(images, 1)
    XCTAssertTrue(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    now = now.addingTimeInterval(1)
    await relaunched.load(job)
    _ = try await relaunched.artwork(query)
    XCTAssertEqual(forecasts, 2)
    XCTAssertEqual(images, 2)
  }
  func testWorkspaceRefreshKeepsWeatherAndScopesCannotShareDiskEntries() async throws {
    let job = WeatherFixtures.job()
    var calls = 0
    let session = AuthSession(
      serviceURL: URL(string: "https://weather-\(UUID().uuidString).example.test"),
      transport: { request in
        struct Workspace: Encodable { let jobs: [Job] }
        let response = try XCTUnwrap(HTTPURLResponse(
          url: XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil))
        return (try JSONEncoder().encode(Workspace(jobs: [job])), response)
      })
    let store = MargaretStore(session: session, weatherLookup: WeatherLookup(
      locate: WeatherFixtures.lookup().locate,
      fetch: { calls += 1; return WeatherFixtures.forecast($0) }, now: { WeatherFixtures.now }))
    await store.weather.load(job)
    await store.refresh()
    await store.weather.load(job)
    XCTAssertNil(store.error)
    XCTAssertEqual(calls, 1)
    let original = WeatherDeviceCache.location(service: "https://one.test", user: "alice", business: "a")
    for scope in [
      ("https://two.test", "alice", "a"), ("https://one.test", "bob", "a"), ("https://one.test", "alice", "b")
    ] {
      XCTAssertNotEqual(original, WeatherDeviceCache.location(service: scope.0, user: scope.1, business: scope.2))
    }
    XCTAssertNil(WeatherDeviceCache.location(service: "https://one.test", user: "", business: "a"))
  }
  func testCorruptDiskDataAndBackwardsClockDoNotBecomeFreshForecasts() async throws {
    let folder = directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let cache = WeatherDeviceCache(directory: folder)
    let key = JobWeatherKey(WeatherFixtures.job())
    cache.save(WeatherReport(location: WeatherFixtures.address, forecast: WeatherFixtures.forecast()),
               for: key, now: WeatherFixtures.now)
    XCTAssertNil(cache.forecast(for: key, now: WeatherFixtures.now.addingTimeInterval(-1)))
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    try Data("invalid".utf8).write(to: XCTUnwrap(files.first))
    XCTAssertNil(cache.forecast(for: key, now: WeatherFixtures.now))
  }
  func testFinishedJobRemovesWeatherWithoutRestartingRefresh() async {
    var now = WeatherFixtures.now
    let job = WeatherFixtures.job()
    let store = JobWeatherStore(lookup: WeatherLookup(
      locate: WeatherFixtures.lookup().locate, fetch: { WeatherFixtures.forecast($0) }, now: { now }))
    await store.load(job)
    now = now.addingTimeInterval(7200)
    let revision = store.revision
    await store.refresh(job)
    XCTAssertNil(store.reports[JobWeatherKey(job)])
    XCTAssertEqual(store.revision, revision)
    XCTAssertEqual(store.errors[JobWeatherKey(job)], ForecastError.past.localizedDescription)
  }
}
