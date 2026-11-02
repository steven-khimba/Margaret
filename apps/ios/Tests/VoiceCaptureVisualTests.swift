import SwiftUI
import XCTest
@testable import Margaret

@MainActor final class VoiceCaptureVisualTests: XCTestCase {
  private struct Answer: Encodable {
    let operation: String
    let sdp = "v=0 fixture"
    let expiresAt = (Date().timeIntervalSince1970 + 600) * 1000
  }
  private var api: VoiceAPI {
    VoiceAPI { path, _, body in
      if path == "api/voice" { return Data("{\"available\":true}".utf8) }
      if path.hasSuffix("/end") { return Data("{\"ended\":true}".utf8) }
      return try JSONEncoder().encode(Answer(operation: XCTUnwrap(body as? VoiceOffer).operation))
    }
  }
  func testLiveCaptureAndConfirmationInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] { try await review(dark: dark, large: large) }
    }
  }
  private func review(dark: Bool, large: Bool) async throws {
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    await call.start()
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(rootView: CallView(call: call)
      .environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer { window.isHidden = true; original?.makeKey() }
    let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    try await capture(window, name: "Connecting disabled controls \(variant)", large: large)
    transport.onEvent?(.connected)
    call.codes.override(.eircode)
    try await capture(window, name: "Preparing capture \(variant)", large: large)
    let command = try XCTUnwrap(transport.captureCommands.last)
    transport.onEvent?(.captureBoundary(.init(commandID: command.commandID, endMs: 100)))
    transport.onEvent?(.inputFragment(.init(id: "delta1", text: "dee zero two ex ", startMs: 100, endMs: 200)))
    try await capture(window, name: "Live partial Eircode \(variant)", large: large)
    transport.onEvent?(.inputFragment(.init(id: "unclear", text: " banana", startMs: 200, endMs: 300)))
    try await capture(window, name: "Unclear partial code \(variant)", large: large)
    show(call, value: "D02 XR20", id: "code")
    try await capture(window, name: "Confirm Eircode \(variant)", large: large)
    call.codes.confirm("code")
    try await capture(window, name: "Confirmed Eircode \(variant)", large: large)
    call.codes.correct("code")
    transport.onEvent?(.inputFragment(.init(id: "old", text: "old speech", startMs: 0, endMs: 50)))
    try await capture(window, name: "Correction reset \(variant)", large: large)
    try await otherDetails(call, window: window, variant: variant, large: large)
    await call.end()
    try await capture(window, name: "Ended clears capture \(variant)", large: large)
  }
  private func otherDetails(_ call: VoiceSession, window: UIWindow, variant: String, large: Bool) async throws {
    call.codes.override(.phone)
    show(call, value: "+353871234567", id: "phone")
    try await capture(window, name: "Confirm phone \(variant)", large: large)
    call.codes.override(.county)
    try await capture(window, name: "County presets \(variant)", large: large)
    call.codes.choosePreset("Cork")
    try await capture(window, name: "Confirm selected county \(variant)", large: large)
    call.codes.override(.dublinDistrict)
    try await capture(window, name: "Dublin presets \(variant)", large: large)
    try await Task.sleep(for: .milliseconds(5100))
    try await capture(window, name: "Live text unavailable \(variant)", large: large)
    call.codes.override(.text)
    show(call, value: "Use the side entrance on Kildare Street. Ring the bell marked Office; deliveries before 10 am.",
      id: "text")
    try await capture(window, name: "Confirm complex detail \(variant)", large: large)
  }
  private func show(_ call: VoiceSession, value: String, id: String) {
    call.codes.receive(.init(id: id, readback: true, request: .init(kind: call.codes.capture?.kind ?? .text,
      customer: "This call", value: value, confirmationRequired: true, captureID: call.codes.capture?.id)))
  }
  private func capture(_ window: UIWindow, name: String, large: Bool) async throws {
    scroll(window, bottom: false)
    try await Task.sleep(for: .milliseconds(250))
    record(window, name: name)
    if large {
      scrollMiddle(window)
      try await Task.sleep(for: .milliseconds(100))
      record(window, name: name + " middle")
      scroll(window, bottom: true)
      try await Task.sleep(for: .milliseconds(100))
      record(window, name: name + " lower")
    }
  }
  private func scrollMiddle(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      let offset = max(0, scroll.contentSize.height - scroll.bounds.height) / 2
      scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
    }
    for child in view.subviews { scrollMiddle(child) }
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
    let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    })
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
