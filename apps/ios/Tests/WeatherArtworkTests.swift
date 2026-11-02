import UIKit
import XCTest

@testable import Margaret

@MainActor final class WeatherArtworkTests: XCTestCase {
  private func fixture() throws -> (WeatherArtwork, WeatherArtworkQuery) {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "weather-artwork-example", withExtension: "json"))
    let artwork = try JSONDecoder().decode(WeatherArtwork.self, from: Data(contentsOf: url))
    let query = WeatherArtworkQuery(
      report: WeatherReport(location: WeatherFixtures.address, forecast: WeatherFixtures.forecast()),
      job: WeatherFixtures.job(), size: CGSize(width: 480, height: artwork.height), dark: false)
    return (artwork, query)
  }
  func testServerPNGDecodesAtItsDeclaredDimensions() throws {
    let (artwork, query) = try fixture()
    let image = try artwork.image(for: query)
    XCTAssertEqual(image.size.width, CGFloat(query.width))
    XCTAssertEqual(image.size.height, CGFloat(query.height))
  }
  func testInvalidImageMetadataAndBytesAreRejected() throws {
    let (artwork, query) = try fixture()
    let wrongDimensions = WeatherArtwork(
      version: 1, contentType: "image/png", width: artwork.width, height: artwork.height + 16,
      data: artwork.data)
    XCTAssertThrowsError(try wrongDimensions.image(for: query))
    let invalid = WeatherArtwork(
      version: 1, contentType: "image/png", width: query.width, height: query.height,
      data: Data("<svg/>".utf8).base64EncodedString())
    XCTAssertThrowsError(try invalid.image(for: query))
  }
  func testImageCacheClearsWithTheWorkspace() async throws {
    let (artwork, query) = try fixture()
    var calls = 0
    let store = JobWeatherStore(lookup: WeatherFixtures.lookup(), artwork: { _ in
      calls += 1
      return artwork
    })
    _ = try await store.artwork(query)
    _ = try await store.artwork(query)
    XCTAssertEqual(calls, 1)
    store.cancel()
    _ = try await store.artwork(query)
    XCTAssertEqual(calls, 2)
  }
  func testConcurrentViewsShareArtworkEvenWhenOneViewDisappears() async throws {
    let (artwork, query) = try fixture()
    var calls = 0
    var release: CheckedContinuation<WeatherArtwork, Error>?
    let store = JobWeatherStore(lookup: WeatherFixtures.lookup(), artwork: { _ in
      calls += 1
      return try await withCheckedThrowingContinuation { release = $0 }
    })
    let first = Task { try await store.artwork(query) }
    let second = Task { try await store.artwork(query) }
    for _ in 0..<100 where release == nil { await Task.yield() }
    first.cancel()
    try XCTUnwrap(release).resume(returning: artwork)
    do {
      _ = try await first.value
      XCTFail("Cancelled view received artwork")
    } catch is CancellationError {}
    _ = try await second.value
    _ = try await store.artwork(query)
    XCTAssertEqual(calls, 1)
  }
  func testLateArtworkCannotRepopulateACancelledWorkspace() async throws {
    let (artwork, query) = try fixture()
    var calls = 0
    var release: CheckedContinuation<WeatherArtwork, Error>?
    let store = JobWeatherStore(lookup: WeatherFixtures.lookup(), artwork: { _ in
      calls += 1
      if calls == 1 { return try await withCheckedThrowingContinuation { release = $0 } }
      return artwork
    })
    let first = Task { try await store.artwork(query) }
    for _ in 0..<100 where release == nil { await Task.yield() }
    store.cancel()
    _ = try await store.artwork(query)
    try XCTUnwrap(release).resume(returning: artwork)
    do {
      _ = try await first.value
      XCTFail("Old workspace artwork was accepted")
    } catch is CancellationError {}
    _ = try await store.artwork(query)
    XCTAssertEqual(calls, 2)
  }
}
