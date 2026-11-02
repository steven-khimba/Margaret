import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class CallEircodeVisualTests: XCTestCase {
  private struct Answer: Encodable {
    let operation: String
    let sdp: String
    let expiresAt: Double
  }
  private var api: VoiceAPI {
    VoiceAPI { path, _, body in
      if path == "api/voice" { return Data("{\"available\":true}".utf8) }
      if path.hasSuffix("/end") { return Data("{\"ended\":true}".utf8) }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONEncoder().encode(Answer(
        operation: offer.operation, sdp: "v=0 fixture", expiresAt: (Date().timeIntervalSince1970 + 600) * 1000))
    }
  }
  func testReadBackUnderTheOrbInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] { try await review(dark: dark, large: large) }
    }
  }
  private func review(dark: Bool, large: Bool) async throws {
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    await call.start()
    transport.onEvent?(.connected)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    func show<V: View>(_ view: V) {
      window.rootViewController = UIHostingController(rootView: view.environment(
        \.dynamicTypeSize, large ? .accessibility5 : .large))
    }
    show(CallView(call: call))
    window.makeKeyAndVisible()
    defer { window.isHidden = true; original?.makeKey() }
    let check = VoiceEircodeCheck(id: "check", request: .init(customer: "Public venue", spokenCode: "D02 XR20"))
    transport.onEvent?(.eircodeCheck(check))
    try await capture(window, name: "Code read-back \(variant)", large: large)
    let lookup = VoiceAddressLookup(id: "lookup", request: .init(customer: "Public venue", eircode: "D02 XR20"))
    call.eircode.lookingUp(lookup)
    try await capture(window, name: "Address lookup \(variant)", large: large)
    call.eircode.finished(lookup, match: AddressMatch(
      eircode: "D02 XR20", address: "Leinster House\nKildare Street\nDublin 2\nD02 XR20\nIreland"))
    try await capture(window, name: "Matched address \(variant)", large: large)
    let item = try XCTUnwrap(call.eircode.item)
    call.eircode.finished(lookup, match: nil)
    try await capture(window, name: "Manual fallback \(variant)", large: large)
    call.eircode.lookingUp(lookup, limited: true)
    try await capture(window, name: "Lookup limit \(variant)", large: large)
    transport.onEvent?(.eircodeCheck(.init(
      id: "invalid", request: .init(customer: "Public venue", spokenCode: "dee oh two"))))
    try await capture(window, name: "Repeat unclear code \(variant)", large: large)
    await call.end()
    try await capture(window, name: "Call ended clears code \(variant)", large: large)
    show(VStack(spacing: 0) {
      MargaretHeader(title: "Margaret.", wordmark: true)
      MargaretPage { CallEircodeView(item: item, expanded: true) }
      MargaretBottomAction { Button("End call") {} }
    }.background(MargaretTheme.ground))
    try await capture(window, name: "Expanded address \(variant)", large: large)
  }
  private func capture(_ window: UIWindow, name: String, large: Bool) async throws {
    scroll(window, bottom: false)
    try await Task.sleep(for: .milliseconds(300))
    record(window, name: name)
    if large {
      scroll(window, bottom: true)
      try await Task.sleep(for: .milliseconds(100))
      record(window, name: name + " lower")
    }
  }
  private func scroll(_ view: UIView, bottom: Bool) {
    if let scroll = view as? UIScrollView {
      let offset = bottom ? max(0, scroll.contentSize.height - scroll.bounds.height) : 0
      scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
    }
    for child in view.subviews { self.scroll(child, bottom: bottom) }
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
