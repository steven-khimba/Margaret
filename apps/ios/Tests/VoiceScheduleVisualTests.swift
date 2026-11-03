import SwiftUI
import XCTest
@testable import Margaret

@MainActor final class VoiceScheduleVisualTests: XCTestCase {
  func testPlannedTimeReviewLoadingSavingErrorAndJobChoice() async throws {
    for dark in [false, true] {
      for large in [false, true] { try await review(dark: dark, large: large) }
    }
  }
  private func review(dark: Bool, large: Bool) async throws {
    let job = Job(id: "fixture-job", title: "Remove the garden stump", customer: "Sample Customer",
      site: "Sample cottage", status: "enquiry", customerID: "fixture-customer", contextVersion: 1, version: 1)
    var resumeLoad: CheckedContinuation<Data, Error>?
    var resumeSave: CheckedContinuation<Data, Error>?
    let api = VoiceAPI { path, _, body in
      if path == "api/voice" { return Data(#"{"available":true}"#.utf8) }
      if path.hasSuffix("/end") { return Data(#"{"ended":true}"#.utf8) }
      if path == "api/bootstrap" {
        return try await withCheckedThrowingContinuation { resumeLoad = $0 }
      }
      if path.hasPrefix("api/jobs/") { return try JSONEncoder().encode(job) }
      if path == "api/voice/schedule" {
        return try await withCheckedThrowingContinuation { resumeSave = $0 }
      }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONSerialization.data(withJSONObject: ["operation": offer.operation,
        "sdp": "v=0 fixture", "expiresAt": (Date().timeIntervalSince1970 + 600) * 1000])
    }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    call.schedule.bindSavedJob(job)
    await call.start()
    transport.onEvent?(.connected)
    let (window, original) = try host(call, dark: dark, large: large)
    defer { window.isHidden = true; original?.makeKey() }
    let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    try await Task.sleep(for: .milliseconds(300))
    transport.onEvent?(.schedule(.init(id: "time", details: .init(
      scheduledAt: "2026-11-05T08:00:00Z", timeZone: "Europe/Dublin", durationMinutes: 240))))
    try await capture(window, "Loading planned time \(variant)")
    let load = try XCTUnwrap(resumeLoad)
    resumeLoad = nil
    load.resume(returning: try JSONEncoder().encode(["jobs": [job]]))
    try await capture(window, "Review planned time \(variant)")
    try await capture(window, "Review planned time lower \(variant)", lower: true)
    XCTAssertEqual(call.schedule.selected?.id, job.id)
    let saving = Task { await call.schedule.save() }
    await Task.yield()
    try await capture(window, "Saving planned time \(variant)", lower: true)
    let save = try XCTUnwrap(resumeSave)
    resumeSave = nil
    save.resume(throwing: VoiceError.connection)
    await saving.value
    try await capture(window, "Planned time error \(variant)", lower: true)
    call.schedule.cancel()
    try await Task.sleep(for: .milliseconds(300))
    await call.end()
    try await choices(window, job: job, variant: variant, large: large)
  }
  private func host(_ call: VoiceSession, dark: Bool, large: Bool) throws -> (UIWindow, UIWindow?) {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(rootView: CallView(call: call)
      .environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    return (window, original)
  }
  private func choices(_ window: UIWindow, job: Job, variant: String, large: Bool) async throws {
    for empty in [false, true] {
      let selection = VoiceScheduleCoordinator(api: VoiceAPI { _, _, _ in
        try JSONEncoder().encode(["jobs": empty ? [] : [job]])
      }, transport: VoiceFixtureTransport())
      selection.receive(.init(id: "choice", details: .init(scheduledAt: nil,
        timeZone: "Europe/Dublin", durationMinutes: nil)), busy: false)
      window.rootViewController = UIHostingController(rootView: VoiceScheduleReview(coordinator: selection)
        .environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
      try await capture(window, "\(empty ? "Empty jobs" : "Choose job") \(variant)")
    }
  }
  private func capture(_ window: UIWindow, _ name: String, lower: Bool = false) async throws {
    try await Task.sleep(for: .milliseconds(500))
    if lower { scroll(window) }
    window.layoutIfNeeded()
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
  private func scroll(_ view: UIView) {
    if let page = view as? UIScrollView {
      page.setContentOffset(CGPoint(x: 0, y: max(0, page.contentSize.height - page.bounds.height)), animated: false)
    }
    for child in view.subviews { scroll(child) }
  }
}
