import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class WeatherVisualTests: XCTestCase {
  private var previewWindow: UIWindow?
  private var originalWindow: UIWindow?
  override func tearDown() async throws {
    await MainActor.run {
      previewWindow?.isHidden = true
      previewWindow?.rootViewController = nil
      previewWindow = nil
      originalWindow?.makeKey()
      originalWindow = nil
    }
    try await super.tearDown()
  }
  func testLightWeather() async throws {
    try await variants(
      dark: false, large: false, states: ["sun", "rain", "night", "unknown probability"],
      forms: false)
  }
  func testLightChangingWeather() async throws {
    try await variants(
      dark: false, large: false, states: ["changing", "brief rain", "partial"], forms: false)
  }
  func testLightUnknownWeather() async throws {
    try await variants(
      dark: false, large: false,
      states: ["unavailable", "outside range", "past", "loading", "not planned"], forms: false)
  }
  func testLightForms() async throws {
    try await variants(dark: false, large: false, states: [], forms: true)
  }
  func testDarkWeather() async throws {
    try await variants(
      dark: true, large: false, states: ["sun", "rain", "night", "unknown probability"],
      forms: false)
  }
  func testDarkChangingWeather() async throws {
    try await variants(
      dark: true, large: false, states: ["changing", "brief rain", "partial"], forms: false)
  }
  func testDarkUnknownWeather() async throws {
    try await variants(
      dark: true, large: false,
      states: ["unavailable", "outside range", "past", "loading", "not planned"], forms: false)
  }
  func testDarkForms() async throws {
    try await variants(dark: true, large: false, states: [], forms: true)
  }
  func testLightAccessibilityWeather() async throws {
    try await variants(
      dark: false, large: true, states: ["sun", "rain", "night", "unknown probability"],
      forms: false)
  }
  func testLightAccessibilityChangingWeather() async throws {
    try await variants(
      dark: false, large: true, states: ["changing", "brief rain", "partial"], forms: false)
  }
  func testLightAccessibilityUnknownWeather() async throws {
    try await variants(
      dark: false, large: true,
      states: ["unavailable", "outside range", "past", "loading", "not planned"], forms: false)
  }
  func testLightAccessibilityForms() async throws {
    try await variants(dark: false, large: true, states: [], forms: true)
  }
  func testDarkAccessibilityWeather() async throws {
    try await variants(
      dark: true, large: true, states: ["sun", "rain", "night", "unknown probability"], forms: false
    )
  }
  func testDarkAccessibilityChangingWeather() async throws {
    try await variants(
      dark: true, large: true, states: ["changing", "brief rain", "partial"], forms: false)
  }
  func testDarkAccessibilityUnknownWeather() async throws {
    try await variants(
      dark: true, large: true,
      states: ["unavailable", "outside range", "past", "loading", "not planned"], forms: false)
  }
  func testDarkAccessibilityForms() async throws {
    try await variants(dark: true, large: true, states: [], forms: true)
  }
  private func variants(dark: Bool, large: Bool, states: [String], forms: Bool) async throws {
    let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    for state in states {
      var job = WeatherFixtures.job(
        date: state == "outside range"
          ? WeatherFixtures.now.addingTimeInterval(12 * 86400)
          : state == "past" ? WeatherFixtures.now.addingTimeInterval(-86400) : nil)
      if ["sun", "rain", "changing", "brief rain", "partial", "night"].contains(state)
        || WeatherSymbol.all[state] != nil {
        job.durationMinutes = 480
      }
      if state == "not planned" { job.scheduledAt = nil }
      let store = store(job: job, state: state)
      try await capture(
        JobView(store: store, job: job), name: "Weather \(state) \(variant)", dark: dark,
        large: large)
      if state == "rain" {
        try await capture(
          JobView(store: store, job: job, customerExpanded: true),
          name: "Weather expanded customer \(variant)", dark: dark, large: large)
      }
      store.weather.cancel()
    }
    guard forms else { return }
    var job = WeatherFixtures.job()
    job.durationMinutes = 480
    let store = store(job: job, state: "rain")
    try await capture(
      HomeView(store: store), name: "Job list weather icon \(variant)", dark: dark, large: large
    )
    store.weather.cancel()
    await store.weather.load(job)
    try await capture(
      WeatherDetailPreview(job: job, store: store.weather),
      name: "Expanded forecast \(variant)", dark: dark, large: large)
    try await capture(
      JobScheduleView(store: store, job: job), name: "Planned time sheet \(variant)",
      dark: dark, large: large)
    store.memory.enquiry = EnquiryDraft(
      customer: "Public venue", title: "Repair the patio", site: WeatherFixtures.address,
      scheduledAt: job.scheduledAt)
    try await capture(
      EnquiryView(store: store, onCreated: { _ in }), name: "New job planned time \(variant)",
      dark: dark, large: large)
    store.memory.enquiry = EnquiryDraft()
    try await extraScheduleStates(job: job, variant: variant, dark: dark, large: large)
  }
  private func extraScheduleStates(job: Job, variant: String, dark: Bool, large: Bool) async throws {
    for state in ["schedule error", "read only"] {
      let store = store(job: job, state: state)
      if state == "read only" {
        store.session.businessID = "visual-business"
        store.session.businesses = [Business(id: "visual-business", name: "Fixture", role: "crew")]
      }
      try await capture(
        JobScheduleView(store: store, job: job), name: "Schedule \(state) \(variant)", dark: dark,
        large: large)
    }
  }
  private func store(job: Job, state: String) -> MargaretStore {
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        if state == "schedule error" { throw URLError(.notConnectedToInternet) }
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        if url.lastPathComponent == "customers" { return (Data("[]".utf8), response) }
        if url.lastPathComponent == "bootstrap" {
          struct Workspace: Encodable { let jobs: [Job] }
          return (try JSONEncoder().encode(Workspace(jobs: [job])), response)
        }
        var json = try XCTUnwrap(String(data: JSONEncoder().encode(job), encoding: .utf8))
        json.removeLast()
        json += ",\"notes\":[]}"
        return (Data(json.utf8), response)
      })
    let lookup = WeatherLookup(
      locate: WeatherFixtures.lookup().locate,
      fetch: { query in
        if state == "unavailable" { throw ForecastError.unavailable }
        if state == "loading" { try await Task.sleep(for: .seconds(5)) }
        let hour =
          (JobDate.parse(query.dateTime) ?? WeatherFixtures.now).timeIntervalSince(
            job.plannedDate ?? WeatherFixtures.now) / 3600
        if state == "partial" && hour > 3 { throw ForecastError.unavailable }
        let rain =
          state == "rain" || (state == "changing" && hour >= 3 && hour < 6)
          || (state == "brief rain" && hour >= 4 && hour < 5) || (state == "partial" && hour >= 2)
        return WeatherFixtures.forecast(
          query,
          symbol: WeatherSymbol.all[state]?.code
            ?? (rain ? "rain" : state == "night" ? "clearsky_night" : "clearsky_day"),
          chance: rain ? (state == "brief rain" ? 1 : 70) : nil)
      }, now: { WeatherFixtures.now })
    let store = MargaretStore(
      session: session, weatherLookup: lookup, weatherArtwork: WeatherFixtures.artwork)
    store.jobs = [job]
    store.memory.lastJobID = job.id
    return store
  }
  private func capture<Content: View>(_ content: Content, name: String, dark: Bool, large: Bool)
    async throws {
    // XCTest may begin before the application scene has connected on a fresh launch.
    for _ in 0..<40 where UIApplication.shared.connectedScenes.isEmpty {
      try await Task.sleep(for: .milliseconds(50))
    }
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    if previewWindow == nil {
      originalWindow = scene.windows.first(where: \.isKeyWindow)
      previewWindow = UIWindow(windowScene: scene)
    }
    let window = try XCTUnwrap(previewWindow)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView: content.environment(\.dynamicTypeSize, large ? .accessibility5 : .large)
        .environment(\.scenePhase, .active))
    window.makeKeyAndVisible()
    defer {
      window.rootViewController = nil
    }
    try await Task.sleep(for: .milliseconds(600))
    try record(window, name: name)
    bottom(window)
    try await Task.sleep(for: .milliseconds(100))
    try record(window, name: name + " lower")
  }
  private func bottom(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      scroll.setContentOffset(
        CGPoint(
          x: 0,
          y: max(
            -scroll.adjustedContentInset.top,
            scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)),
        animated: false)
    }
    for child in view.subviews { bottom(child) }
  }
  private func record(_ window: UIWindow, name: String) throws {
    window.layoutIfNeeded()
    try autoreleasepool {
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
      }
      let data = try XCTUnwrap(image.pngData())
      let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
  }
}

private struct WeatherDetailPreview: View {
  let job: Job
  let store: JobWeatherStore
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Job", close: {})
      MargaretPage {
        Text(job.title).font(.title.weight(.semibold))
        Text(job.plannedDate.map { JobDate.label($0, zone: job.zone) } ?? "")
        JobWeatherView(job: job, store: store).frame(height: 200)
      }
    }.background(MargaretTheme.ground).foregroundStyle(MargaretTheme.ink)
  }
}

extension WeatherVisualTests {
  func testMETLightPrecipitation() async throws {
    try await variants(
      dark: false, large: false,
      states: ["lightrain", "heavyrain", "sleetandthunder", "heavysnowandthunder"], forms: false)
  }
  func testMETDarkPrecipitation() async throws {
    try await variants(
      dark: true, large: false,
      states: ["lightrain", "heavyrain", "sleetandthunder", "heavysnowandthunder"], forms: false)
  }
  func testMETLightSkies() async throws {
    try await variants(
      dark: false, large: false,
      states: ["fair_day", "partlycloudy_polartwilight", "rainshowers_night", "fog"], forms: false)
  }
  func testMETDarkSkies() async throws {
    try await variants(
      dark: true, large: false,
      states: ["fair_day", "partlycloudy_polartwilight", "rainshowers_night", "fog"], forms: false)
  }
  func testMETLightAccessibility() async throws {
    try await variants(
      dark: false, large: true,
      states: ["lightssleetshowersandthunder_polartwilight", "heavysnowshowers_day"], forms: false)
  }
  func testMETDarkAccessibility() async throws {
    try await variants(
      dark: true, large: true,
      states: ["lightssleetshowersandthunder_polartwilight", "heavysnowshowers_day"], forms: false)
  }
}
