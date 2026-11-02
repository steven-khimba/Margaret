import SwiftUI
import XCTest

@testable import Margaret

/// Actual SwiftUI rendering in the simulator host, with a fixture media transport.
@MainActor final class VoiceVisualTests: XCTestCase {
  private struct Answer: Encodable {
    let operation: String
    let sdp: String
    let expiresAt: Double
  }
  func testCallStatesInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        try await review(dark: dark, large: large)
      }
    }
  }

  private func review(dark: Bool, large: Bool) async throws {
    let api = VoiceAPI { path, _, body in
      if path == "api/voice" { return Data("{\"available\":true}".utf8) }
      if path.hasSuffix("/end") { return Data("{\"ended\":true}".utf8) }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONEncoder().encode(
        Answer(
          operation: offer.operation, sdp: "v=0 fixture answer",
          expiresAt: (Date().timeIntervalSince1970 + 600) * 1000))
    }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    await call.start()
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView:
        CallView(call: call).environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      original?.makeKey()
    }
    let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    try await capture(window, name: "Connecting \(variant)")
    transport.onEvent?(.connected)
    try await capture(window, name: "Connected \(variant)")
    call.toggleMute()
    call.toggleSpeaker()
    try await capture(window, name: "Muted on speaker \(variant)")
    await call.end()
    try await capture(window, name: "Ended \(variant)")
    XCTAssertTrue(transport.closed)
    try await captureDeniedMicrophone(api: api, window: window, large: large, variant: variant)
  }

  private func captureDeniedMicrophone(
    api: VoiceAPI, window: UIWindow, large: Bool, variant: String
  ) async throws {
    let call = VoiceSession(
      api: api, transport: NativeVoiceTransport(permission: { false }), tone: VoiceFixtureTone())
    await call.start()
    XCTAssertTrue(call.needsMicrophone)
    window.rootViewController = UIHostingController(
      rootView: CallView(call: call).environment(
        \.dynamicTypeSize, large ? .accessibility5 : .large))
    try await capture(window, name: "Microphone permission off \(variant)")
  }

  private func capture(_ window: UIWindow, name: String) async throws {
    try await Task.sleep(for: .milliseconds(250))
    window.layoutIfNeeded()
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
