import XCTest

@testable import Margaret

@MainActor final class VoiceWeatherTests: XCTestCase {
  func testOnlyCompletedBoundedWeatherCallsAreActionable() {
    let item = VoiceWireItem(
      type: "function_call", callID: "weather-1", name: "get_weather",
      arguments: """
        {"customer":"Venue","address":"D02 XR20",
         "dateTime":"2026-11-02T11:30:00Z","timeZone":"Europe/Dublin"}
        """
    )
    let done = VoiceWireEvent(
      type: "response.event", event: .init(type: "response.output_item.done", item: item))
    XCTAssertNotNil(done.weatherCall)
    XCTAssertNil(done.proposal)
    XCTAssertNil(
      VoiceWireEvent(
        type: "response.event",
        event: .init(type: "response.function_call_arguments.done", item: item)
      ).weatherCall)
    XCTAssertTrue(
      VoiceWeatherRequest(
        customer: "Venue", address: "Dublin", dateTime: "tomorrow", timeZone: "Europe/Dublin"
      ).valid)
  }
  func testAmbiguousWeatherDetailsResumeTheCallWithAClarification() {
    let transport = VoiceFixtureTransport()
    let coordinator = VoiceWeatherCoordinator(
      transport: transport,
      lookup: WeatherLookup(
        locate: { _ in
          XCTFail("Ambiguous details must not reach geocoding")
          throw ForecastError.location
        },
        fetch: { _ in
          XCTFail("Ambiguous details must not reach the provider")
          throw ForecastError.unavailable
        }))
    coordinator.receive(
      .init(
        id: "date",
        request: .init(
          customer: "Venue", address: "Dublin", dateTime: "tomorrow morning",
          timeZone: "Europe/Dublin")))
    coordinator.receive(
      .init(
        id: "zone",
        request: .init(
          customer: "Venue", address: "Dublin", dateTime: "2026-11-02T11:30:00Z",
          timeZone: "Irish time")))
    XCTAssertEqual(transport.results.map(\.status), ["clarify_date_time", "clarify_time_zone"])
    coordinator.close()
  }
  func testDuplicateCallsAndCustomerResultsStaySeparatedWithoutSavingAnything() async {
    let transport = VoiceFixtureTransport()
    var lookups = 0
    let coordinator = VoiceWeatherCoordinator(
      transport: transport,
      lookup: WeatherLookup(
        locate: WeatherFixtures.lookup().locate,
        fetch: { query in
          lookups += 1
          return WeatherFixtures.forecast(query)
        }, now: { WeatherFixtures.now }))
    let request = VoiceWeatherRequest(
      customer: "A", address: "D02 XR20", dateTime: WeatherFixtures.query().dateTime,
      timeZone: "Europe/Dublin")
    let first = VoiceWeatherCall(id: "one", request: request)
    coordinator.receive(first)
    coordinator.receive(first)
    for _ in 0..<10 { await Task.yield() }
    coordinator.receive(
      VoiceWeatherCall(
        id: "two",
        request: .init(
          customer: "B", address: request.address, dateTime: request.dateTime,
          timeZone: request.timeZone)))
    for _ in 0..<10 { await Task.yield() }
    XCTAssertEqual(lookups, 2)
    XCTAssertEqual(transport.resultIDs, ["one", "two"])
    XCTAssertEqual(transport.results.map(\.customer), ["A", "B"])
    XCTAssertTrue(transport.results.allSatisfy { $0.jobID == nil })
    XCTAssertNotNil(transport.results.last?.weather)
    coordinator.close()
  }
  func testEndingCallDropsLateWeatherAndNeverClaimsASuccessfulLookup() async throws {
    var release: CheckedContinuation<JobForecast, Error>?
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(
      api: VoiceAPI { _, _, _ in
        XCTFail("No job save is authorized")
        throw VoiceError.connection
      },
      transport: transport, tone: VoiceFixtureTone(),
      weatherLookup: WeatherLookup(
        locate: WeatherFixtures.lookup().locate,
        fetch: { _ in try await withCheckedThrowingContinuation { release = $0 } },
        now: { WeatherFixtures.now }))
    transport.onEvent?(
      .weather(
        .init(
          id: "weather",
          request: .init(
            customer: "Venue", address: "D02 XR20", dateTime: WeatherFixtures.query().dateTime,
            timeZone: "Europe/Dublin"))))
    for _ in 0..<10 { await Task.yield() }
    await call.end()
    try XCTUnwrap(release).resume(returning: WeatherFixtures.forecast())
    for _ in 0..<10 { await Task.yield() }
    XCTAssertTrue(transport.results.isEmpty)
    XCTAssertTrue(transport.closed)
  }
}
