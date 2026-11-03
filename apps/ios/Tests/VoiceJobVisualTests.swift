import SwiftUI
import XCTest
@testable import Margaret

@MainActor final class VoiceJobVisualTests: XCTestCase {
  func testJobReviewSavingAndErrorInLightDarkAndLargeText() async throws {
    for dark in [false, true] {
      for large in [false, true] { try await review(dark: dark, large: large) }
    }
  }
  private func review(dark: Bool, large: Bool) async throws {
    var resume: CheckedContinuation<Data, Error>?
    let api = VoiceAPI { path, _, body in
      if path == "api/voice" { return Data("{\"available\":true}".utf8) }
      if path.hasSuffix("/end") { return Data("{\"ended\":true}".utf8) }
      if path == "api/voice/jobs" {
        return try await withCheckedThrowingContinuation { resume = $0 }
      }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONEncoder().encode(Answer(operation: offer.operation,
        sdp: "v=0 fixture", expiresAt: (Date().timeIntervalSince1970 + 600) * 1000))
    }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    let proposal = VoiceJobProposal(id: "visual-fixture", details: VoiceJobDetails(
      customer: "Test Customer", title: "Paint the garden gate", site: "Test Cottage", trade: "painting",
      phone: "087 123 4567", durationMinutes: 240, scheduledAt: "2026-11-05T09:00:00Z", timeZone: "Europe/Dublin"))
    await call.start()
    transport.onEvent?(.connected)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(rootView:
      CallView(call: call)
        .environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    try await Task.sleep(for: .milliseconds(250))
    call.jobs.receive(proposal)
    defer { window.isHidden = true; original?.makeKey() }
    let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    try await capture(window, name: "Review job \(variant)")
    let saving = Task { await call.saveJob() }
    await Task.yield()
    try await capture(window, name: "Saving job \(variant)")
    XCTAssertTrue(call.savingJob)
    resume?.resume(throwing: VoiceError.connection)
    await saving.value
    XCTAssertFalse(call.savingJob)
    XCTAssertNotNil(call.jobError)
    try await capture(window, name: "Save error \(variant)")
    try await captureLower(window, name: "Save error lower \(variant)")
    call.cancelJob()
    await call.end()
  }
  private struct Answer: Encodable {
    let operation: String
    let sdp: String
    let expiresAt: Double
  }
  private func captureLower(_ window: UIWindow, name: String) async throws {
    func scroll(_ view: UIView) {
      if let page = view as? UIScrollView {
        page.setContentOffset(CGPoint(x: 0, y: max(0, page.contentSize.height - page.bounds.height)), animated: false)
      }
      for child in view.subviews { scroll(child) }
    }
    scroll(window)
    try await capture(window, name: name)
  }
  private func capture(_ window: UIWindow, name: String) async throws {
    try await Task.sleep(for: .milliseconds(250))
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
