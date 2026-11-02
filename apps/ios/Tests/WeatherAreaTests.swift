import XCTest

@testable import Margaret

@MainActor final class WeatherAreaTests: XCTestCase {
  private struct Vector: Decodable {
    let latitude: Double
    let longitude: Double
    let expectedLatitude: Double
    let expectedLongitude: Double
  }
  func testGridMatchesSharedServerFixturesAndKeepsPeriodRequestsInTheSameArea() throws {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "weather-areas", withExtension: "json"))
    let vectors = try JSONDecoder().decode([Vector].self, from: Data(contentsOf: url))
    for value in vectors {
      let point = ForecastArea.point(latitude: value.latitude, longitude: value.longitude)
      XCTAssertEqual(point.latitude, value.expectedLatitude, accuracy: 0.00001)
      XCTAssertEqual(point.longitude, value.expectedLongitude, accuracy: 0.00001)
      let repeated = ForecastArea.point(latitude: point.latitude, longitude: point.longitude)
      XCTAssertEqual(repeated.latitude, point.latitude)
      XCTAssertEqual(repeated.longitude, point.longitude)
    }
  }
  func testQueriesOptIntoTheTenKilometreGrid() throws {
    struct Request: Decodable { let areaGrid: String }
    let request = try JSONDecoder().decode(Request.self, from: JSONEncoder().encode(WeatherFixtures.query()))
    XCTAssertEqual(request.areaGrid, "10km-v1")
  }
  func testAResponseFromAnotherAreaIsRejected() async throws {
    let lookup = WeatherLookup(
      locate: WeatherFixtures.lookup().locate,
      fetch: { query in
        WeatherFixtures.forecast(ForecastQuery(
          latitude: query.latitude + 0.1, longitude: query.longitude,
          dateTime: query.dateTime, timeZone: query.timeZone))
      }, now: { WeatherFixtures.now })
    do {
      _ = try await lookup.get(
        address: WeatherFixtures.address, at: WeatherFixtures.now.addingTimeInterval(5400), zone: "Europe/Dublin")
      XCTFail("Different area accepted")
    } catch ForecastError.unavailable {}
  }
}
