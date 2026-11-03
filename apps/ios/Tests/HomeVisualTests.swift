import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class HomeVisualTests: XCTestCase {
  func testJobsHeadingInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        for state in ["jobs", "draft", "empty", "loading", "error", "crew"] {
          let store = try fixture(state: state)
          defer { store.memory.enquiry = EnquiryDraft() }
          try await capture(store, state: state, dark: dark, large: large)
        }
      }
    }
  }

  private func fixture(state: String) throws -> MargaretStore {
    let jobs = [
      Job(
        id: "trees", title: "Cutting down some trees", customer: "Amy Kearney", site: "",
        status: "enquiry", customerID: "amy", contextVersion: 1),
      Job(
        id: "gate", title: "Repair the side gate", customer: "Conor Byrne", site: "",
        status: "enquiry", customerID: "conor", contextVersion: 1)
    ]
    let data = try JSONEncoder().encode(["jobs": state == "empty" ? [] : jobs])
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        if state == "loading" { try await Task.sleep(for: .seconds(10)) }
        if state == "error" { throw URLError(.notConnectedToInternet) }
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        return (data, response)
      })
    let store = MargaretStore(session: session)
    session.businessID = "visual-business"
    session.businesses = [
      Business(id: "visual-business", name: "Garden care", role: state == "crew" ? "crew" : "owner")
    ]
    store.jobs = ["empty", "loading"].contains(state) ? [] : jobs
    store.memory.lastJobID = "gate"
    if state == "draft" {
      store.memory.enquiry = EnquiryDraft(
        customer: "Niamh Byrne", title: "Paint the hall", site: "")
    }
    return store
  }

  private func capture(_ store: MargaretStore, state: String, dark: Bool, large: Bool) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView: HomeView(store: store)
        .environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      window.rootViewController = nil
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(650))
    let name = "Home \(state) \(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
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
