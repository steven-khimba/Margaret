import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class EnquiryVisualTests: XCTestCase {
  func testRestoredCustomerLoadingAndUnavailableStatesInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        for state in ["restored", "loading", "unavailable", "offline"] {
          let store = fixture(state: state)
          store.memory.enquiry = EnquiryDraft(
            customer: "Same name", title: "Paint the hall and stairs", site: "North site",
            customerId: "selected-customer")
          defer { store.memory.enquiry = EnquiryDraft() }
          try await capture(store, state: state, dark: dark, large: large)
        }
      }
    }
  }
  private func fixture(state: String) -> MargaretStore {
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        if state == "offline" { throw URLError(.notConnectedToInternet) }
        if state == "loading" { try await Task.sleep(for: .seconds(5)) }
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        let customers =
          state == "unavailable"
          ? "[]"
          : """
          [{"id":"selected-customer","name":"Same name","email":"","site":"North site"},
          {"id":"other-customer","name":"Same name","email":"","site":"Other site"}]
          """
        return (Data(customers.utf8), response)
      })
    return MargaretStore(session: session)
  }
  private func capture(_ store: MargaretStore, state: String, dark: Bool, large: Bool) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView: EnquiryView(store: store, onCreated: { _ in })
        .environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(600))
    let name = "Enquiry \(state) \(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    image(window, name: name)
    bottom(window)
    try await Task.sleep(for: .milliseconds(100))
    image(window, name: name + " actions")
  }
  private func bottom(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      scroll.setContentOffset(
        CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
    }
    for child in view.subviews { bottom(child) }
  }
  private func image(_ window: UIWindow, name: String) {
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
