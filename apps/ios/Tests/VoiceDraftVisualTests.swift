import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class VoiceDraftVisualTests: XCTestCase {
  func testLightRegular() async throws { try await screens(dark: false, large: false) }
  func testDarkRegular() async throws { try await screens(dark: true, large: false) }
  func testLightAccessibility() async throws { try await screens(dark: false, large: true) }
  func testDarkAccessibility() async throws { try await screens(dark: true, large: true) }

  func testCallOpensReadyPDFAndSpokenAcceptanceReturnsToConnectedCall() async throws {
    let fixtures = VoiceDocumentDraftTests()
    let transport = VoiceFixtureTransport()
    var api = VoiceAPI { path, _, body in
      if path == "api/voice" { return Data(#"{"available":true}"#.utf8) }
      if path.hasSuffix("/end") { return Data(#"{"ended":true}"#.utf8) }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONSerialization.data(withJSONObject: ["operation": offer.operation,
        "sdp": "v=0 fixture", "expiresAt": (Date().timeIntervalSince1970 + 600) * 1000])
    }
    api.documents = fixtures.api()
    api.context = .job(fixtures.job)
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    await call.start()
    transport.onEvent?(.connected)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.rootViewController = UIHostingController(rootView: CallView(call: call))
    window.makeKeyAndVisible()
    defer { window.isHidden = true; original?.makeKey() }
    transport.onEvent?(.commercial(.init(id: "preview", document: .init(kind: "estimate",
      workDescription: "Repair", notes: "", lines: [.init(description: "Repair", quantity: "1", unitPrice: "100")]))))
    for _ in 0..<100 where call.commercial.draft?.visibleReviewKey == nil {
      try await Task.sleep(for: .milliseconds(50))
    }
    let key = try XCTUnwrap(call.commercial.draft?.visibleReviewKey)
    XCTAssertNotNil(window.rootViewController?.presentedViewController)
    XCTAssertEqual(transport.results.last?.reviewKey, key)
    transport.onEvent?(.pdfReview(.init(id: "accept", key: key, keepLayout: false)))
    for _ in 0..<100 where window.rootViewController?.presentedViewController != nil {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertNil(window.rootViewController?.presentedViewController)
    XCTAssertEqual(call.phase, .connected)
    XCTAssertFalse(transport.closed)
    await call.end()
  }

  private func screens(dark: Bool, large: Bool) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    defer {
      window.isHidden = true
      original?.makeKey()
    }
    let suffix = "\(dark ? "dark" : "light")-\(large ? "large" : "regular")"
    let fixtures = VoiceDocumentDraftTests()
    let unpinned = fixtures.flow(pinned: false)
    await unpinned.load()
    try await capture(
      VoiceDocumentView(draft: unpinned, close: {}), window: window,
      name: "voice-choose-job-\(suffix)", large: large)
    var resume: CheckedContinuation<Void, Error>?
    fixtures.holdSave = { try await withCheckedThrowingContinuation { resume = $0 } }
    let draft = fixtures.flow()
    let loading = Task { await draft.load() }
    for _ in 0..<100 where !draft.saving { await Task.yield() }
    XCTAssertTrue(draft.saving)
    try await capture(
      VoiceDocumentView(draft: draft, close: {}), window: window,
      name: "voice-draft-saving-\(suffix)", large: large)
    resume?.resume()
    await loading.value
    fixtures.holdSave = nil
    XCTAssertNotNil(draft.pdf)
    try await capture(
      VoiceDocumentView(draft: draft, close: {}), window: window,
      name: "voice-draft-pdf-\(suffix)", large: large)
    try await errorsAndEditor(fixtures, window: window, suffix: suffix, large: large)
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(
      api: VoiceAPI { _, _, _ in Data() }, transport: transport, tone: VoiceFixtureTone())
    transport.onEvent?(.endCall("goodbye"))
    await call.end()
    try await capture(
      CallView(call: call), window: window, name: "margaret-ended-call-\(suffix)", large: large)
    XCTAssertTrue(call.endedByMargaret)
  }
  private func errorsAndEditor(
    _ fixtures: VoiceDocumentDraftTests, window: UIWindow, suffix: String, large: Bool
  ) async throws {
    fixtures.failSave = true
    let failure = fixtures.flow()
    await failure.load()
    try await capture(
      VoiceDocumentView(draft: failure, close: {}), window: window,
      name: "voice-draft-save-retry-\(suffix)", large: large)
    fixtures.failSave = false
    fixtures.failPDF = true
    await failure.retry()
    try await capture(
      VoiceDocumentView(draft: failure, close: {}), window: window,
      name: "voice-draft-pdf-retry-\(suffix)", large: large)
    let incomplete = fixtures.flow(price: nil)
    await incomplete.load()
    try await capture(
      VoiceDocumentView(draft: incomplete, close: {}), window: window,
      name: "voice-draft-missing-price-\(suffix)", large: large)
    if let field = textField(in: window) {
      field.becomeFirstResponder()
      try await Task.sleep(for: .milliseconds(300))
      record(window, name: "voice-draft-keyboard-\(suffix)")
      window.endEditing(true)
    }
  }
  private func capture<V: View>(_ view: V, window: UIWindow, name: String, large: Bool) async throws {
    window.rootViewController = UIHostingController(
      rootView: view.environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    try await Task.sleep(for: .milliseconds(name.contains("draft-pdf-") ? 900 : 350))
    record(window, name: name)
    if large {
      scrollBottom(window)
      try await Task.sleep(for: .milliseconds(100))
      record(window, name: name + "-lower")
    }
  }
  private func textField(in view: UIView) -> UITextField? {
    if let field = view as? UITextField { return field }
    return view.subviews.compactMap { textField(in: $0) }.first
  }
  private func scrollBottom(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      scroll.setContentOffset(
        CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
    }
    view.subviews.forEach(scrollBottom)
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
