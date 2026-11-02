import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class WeatherVisualTests: XCTestCase {
  func testWeatherAndPlannedTimeInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
        for state in [
          "sun", "rain", "unknown probability", "unavailable", "outside range", "past", "loading",
          "not planned"
        ] {
          var job = WeatherFixtures.job(
            date: state == "outside range"
              ? WeatherFixtures.now.addingTimeInterval(12 * 86400)
              : state == "past" ? WeatherFixtures.now.addingTimeInterval(-86400) : nil)
          if state == "not planned" { job.scheduledAt = nil }
          let store = store(job: job, state: state)
          try await capture(
            JobView(store: store, job: job), name: "Weather \(state) \(variant)", dark: dark,
            large: large)
          store.weather.cancel()
        }
        let job = WeatherFixtures.job()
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
    }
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
        return WeatherFixtures.forecast(
          query,
          symbol: state == "sun" ? "clearsky_day" : state == "rain" ? "rain" : "partlycloudy_day",
          chance: state == "rain" ? 70 : nil)
      }, now: { WeatherFixtures.now })
    let store = MargaretStore(session: session, weatherLookup: lookup)
    store.jobs = [job]
    store.memory.lastJobID = job.id
    return store
  }
  private func capture<Content: View>(_ content: Content, name: String, dark: Bool, large: Bool)
    async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView: content.environment(\.dynamicTypeSize, large ? .accessibility5 : .large)
        .environment(\.scenePhase, .active))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(600))
    record(window, name: name)
    bottom(window)
    try await Task.sleep(for: .milliseconds(100))
    record(window, name: name + " lower")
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
  private func record(_ window: UIWindow, name: String) {
    window.layoutIfNeeded()
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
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
        JobWeatherView(job: job, store: store, expanded: true)
      }
    }.background(MargaretTheme.ground).foregroundStyle(MargaretTheme.ink)
  }
}
