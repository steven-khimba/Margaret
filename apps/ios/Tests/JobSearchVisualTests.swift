import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class JobSearchVisualTests: XCTestCase {
  func testActiveAndArchivedSearchInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        for archived in [false, true] {
          for state in ["all", "match", "none", "empty", "loading", "error"] {
            let query = state == "match" ? "sinead" : state == "none" ? "garden" : ""
            let (store, model) = try fixture(archived: archived, state: state)
            let name = "\(archived ? "Archived" : "Active") search \(state) \(dark) \(large)"
            if archived {
              try await capture(
                ArchivedJobsView(store: store, model: model, searchQuery: query),
                name: name, dark: dark, large: large)
            } else {
              try await capture(
                HomeView(store: store, searchQuery: query), name: name, dark: dark, large: large)
            }
          }
        }
      }
    }
  }

  private func fixture(archived: Bool, state: String) throws -> (MargaretStore, ArchivedJobsModel) {
    let jobs =
      state == "empty"
      ? []
      : [
        Job(
          id: "gate", title: "Repair the side gate", customer: "Conor Byrne",
          site: "Naas, W91 Y04D", status: "enquiry",
          archivedAt: archived ? "2026-11-03T12:00:00Z" : nil),
        Job(
          id: "hall", title: "Paint the hall", customer: "Sinéad Murphy",
          site: "Dublin 2, D02 XR20", status: "enquiry",
          archivedAt: archived ? "2026-11-03T12:00:00Z" : nil)
      ]
    let data = try JSONEncoder().encode(["jobs": jobs])
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        if state == "loading" { try await Task.sleep(for: .seconds(10)) }
        if state == "error" { throw URLError(.notConnectedToInternet) }
        let response = try XCTUnwrap(
          HTTPURLResponse(
            url: XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil))
        return (data, response)
      })
    let store = MargaretStore(session: session)
    session.businessID = "search-business"
    session.businesses = [Business(id: "search-business", name: "Garden care", role: "owner")]
    store.jobs = archived || ["empty", "loading"].contains(state) ? [] : jobs
    store.archivedJobs = archived && state != "loading" ? jobs : []
    let model = ArchivedJobsModel(
      api: DocumentAPI { _, _, _, _, _ in
        if state == "loading" { try await Task.sleep(for: .seconds(10)) }
        if state == "error" { throw URLError(.notConnectedToInternet) }
        return try JSONEncoder().encode(jobs)
      })
    return (store, model)
  }

  private func capture<Content: View>(_ view: Content, name: String, dark: Bool, large: Bool)
    async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView: view.environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      window.rootViewController = nil
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(650))
    record(window, name: name)
    if large {
      bottom(window)
      try await Task.sleep(for: .milliseconds(100))
      record(window, name: name + " lower")
    }
  }
  private func bottom(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      scroll.setContentOffset(
        CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
    }
    for child in view.subviews { bottom(child) }
  }
  private func record(_ window: UIWindow, name: String) {
    window.layoutIfNeeded()
    let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: picture)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
