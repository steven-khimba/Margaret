import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class ConnectionsVisualTests: XCTestCase {
  func testSettingsAndConnectionStates() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        let session = AuthSession()
        session.user = AuthUser(id: "owner", email: "owner@example.test")
        session.businessID = "garden"
        session.businesses = [Business(id: "garden", name: "Garden care", role: "owner")]
        let store = MargaretStore(session: session)
        try await capture(SettingsView(store: store), "Settings", dark, large)
        for state in ["empty", "connected", "unavailable", "error", "crew"] {
          let fixture = try GmailFixture()
          fixture.connected = state == "connected"
          fixture.available = state != "unavailable"
          fixture.failRead = state == "error"
          let model = fixture.model(owner: state != "crew") { _ in try fixture.callback("connected")
          }
          await model.refresh()
          try await capture(ConnectionsView(connection: model), state, dark, large)
        }
        let fixture = try GmailFixture()
        fixture.connected = true
        let model = fixture.model { _ in try fixture.callback("connected") }
        await model.refresh()
        try await capture(
          ConnectionsView(connection: model, confirmDisconnect: true), "Disconnect confirmation",
          dark, large)
        fixture.failDisconnect = true
        await model.disconnect()
        // Keep the uncertain outcome visible while the next automatic refresh is held.
        fixture.failRead = true
        try await capture(ConnectionsView(connection: model), "Uncertain disconnect", dark, large)
      }
    }
  }
  private func capture<V: View>(_ view: V, _ name: String, _ dark: Bool, _ large: Bool) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView: NavigationStack {
        view.environment(\.dynamicTypeSize, large ? .accessibility5 : .large)
      })
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      window.rootViewController = nil
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(500))
    let label = name + " \(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    record(window, label)
    bottom(window)
    try await Task.sleep(for: .milliseconds(100))
    record(window, label + " lower")
  }
  private func bottom(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      scroll.setContentOffset(
        CGPoint(
          x: 0,
          y: max(
            0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
          )), animated: false)
    }
    for child in view.subviews { bottom(child) }
  }
  private func record(_ window: UIWindow, _ name: String) {
    let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
    let image = renderer.image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
