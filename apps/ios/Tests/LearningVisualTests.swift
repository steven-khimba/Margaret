import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class LearningVisualTests: XCTestCase {
  func testLearningScreensInLightDarkAndAccessibility() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        try await capture(dark: dark, large: large)
      }
    }
  }
  private func capture(dark: Bool, large: Bool) async throws {
    let session = fixtureSession()
    let store = MargaretStore(session: session)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let previous = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    let size: DynamicTypeSize = large ? .accessibility5 : .large
    window.rootViewController = UIHostingController(
      rootView: LearningView(workspace: store).environment(\.dynamicTypeSize, size))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      previous?.makeKey()
    }
    try await image(window, name: "Learning \(dark) \(large)")
    window.rootViewController = UIHostingController(
      rootView: LearningChatView(
        session: session, context: LearningSelection(customerId: "customer-a"),
        label: "Fixture customer · North site"
      ).environment(\.dynamicTypeSize, size))
    try await image(window, name: "Conversation \(dark) \(large)")
    window.rootViewController = UIHostingController(
      rootView: CallSetupView(store: store).environment(\.dynamicTypeSize, size))
    try await image(window, name: "Call context \(dark) \(large)")
    let job = Job(
      id: "fixture-job", title: "Fixture work", customer: "Fixture customer", site: "North site",
      status: "enquiry")
    window.rootViewController = UIHostingController(
      rootView: CustomerLinkView(store: store, job: job).environment(\.dynamicTypeSize, size))
    try await image(window, name: "Customer link \(dark) \(large)")
  }
  private func fixtureSession() -> AuthSession {
    return AuthSession(
      serviceURL: URL(string: "https://fixture.example"),
      transport: { request in
        let body: String
        switch request.url?.path {
        case "/api/customers":
          body =
            "[{\"id\":\"customer-a\",\"name\":\"Fixture customer\",\"email\":\"\",\"site\":\"North site\"}]"
        case "/api/learning/settings":
          body = "{\"enabled\":0,\"generation\":1,\"available\":false,\"used\":0,\"cap\":100}"
        case "/api/learning/memories": body = "{\"memories\":[]}"
        case "/api/conversations": body = "[]"
        case "/api/jobs/fixture-job":
          body = "{\"id\":\"fixture-job\",\"version\":1,\"customer_id\":\"customer-a\"}"
        case "/api/voice": body = "{\"available\":true}"
        default: body = "{\"error\":\"Fixture unavailable\"}"
        }
        let response = try XCTUnwrap(
          HTTPURLResponse(
            url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil))
        return (Data(body.utf8), response)
      })
  }
  private func image(_ window: UIWindow, name: String) async throws {
    try await Task.sleep(for: .milliseconds(350))
    window.layoutIfNeeded()
    let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
    let picture = renderer.image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: picture)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
