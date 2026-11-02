import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class VoiceNoteVisualTests: XCTestCase {
  func testReviewSheetsInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        for action in ["add", "update", "archive"] {
          let coordinator = fixture(action: action)
          let name = "Call note \(action) \(dark ? "dark" : "light") \(large ? "large" : "regular")"
          try await capture(coordinator, name: name, dark: dark, large: large)
        }
      }
    }
  }
  func testSelectionDisabledAndErrorStates() async throws {
    for dark in [false, true] {
      let choice = fixture(action: "update", pinned: false, noteID: nil)
      try await capture(choice, name: "Choose job \(dark)", dark: dark)
      let noteChoice = fixture(action: "archive", noteID: nil)
      try await capture(noteChoice, name: "Choose note \(dark)", dark: dark)
      let empty = fixture(action: "add")
      empty.text = ""
      try await capture(empty, name: "Empty disabled note \(dark)", dark: dark)
      let failed = fixture(action: "update")
      try await capture(failed, name: "Failed save \(dark)", dark: dark, fail: true)
      let largeFailure = fixture(action: "update")
      try await capture(
        largeFailure, name: "Failed save large \(dark)", dark: dark, large: true, fail: true)
    }
  }
  func testReviewKeyboardInBothAppearances() async throws {
    for dark in [false, true] {
      try await capture(
        fixture(action: "add"), name: "Note keyboard \(dark)", dark: dark, keyboard: true)
    }
  }
  private func fixture(action: String, pinned: Bool = true, noteID: String? = "note")
    -> VoiceNoteCoordinator {
    var api = VoiceAPI { path, _, _ in
      if path == "api/bootstrap" {
        return Data(
          """
          {"jobs":[{"id":"job","title":"Patio repair","customer":"Niamh Byrne","site":"Dublin",
          "status":"enquiry","customer_id":"customer","context_version":1}]}
          """.utf8)
      }
      if path.hasPrefix("api/jobs/") {
        return Data(
          """
          {"customer_id":"customer","context_version":1,"notes":[{"id":"note",
          "body":"Side gate is 90 cm wide.","version":1,"status":"active"}]}
          """.utf8)
      }
      throw VoiceError.connection
    }
    if pinned {
      api.context = LearningSelection(customerId: "customer", jobId: "job", contextVersion: 1)
    }
    let coordinator = VoiceNoteCoordinator(api: api, transport: VoiceFixtureTransport())
    coordinator.receive(
      VoiceNoteCall(
        id: "call",
        details: VoiceNoteDetails(
          action: action,
          noteId: action == "add" ? nil : noteID,
          text: action == "archive" ? "" : "Gate is 95 cm wide. Bring the narrow wheelbarrow.")),
      busy: false)
    return coordinator
  }
  private func capture(
    _ coordinator: VoiceNoteCoordinator, name: String, dark: Bool,
    large: Bool = false, fail: Bool = false, keyboard: Bool = false
  ) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView:
        Text("Call Margaret").sheet(isPresented: .constant(true)) {
          VoiceNoteReview(coordinator: coordinator)
            .environment(\.dynamicTypeSize, large ? .accessibility5 : .large)
        })
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(650))
    if fail { await coordinator.save() }
    if keyboard {
      try XCTUnwrap(textView(in: window)).becomeFirstResponder()
      try await Task.sleep(for: .milliseconds(500))
      print(dark ? "CALL_NOTE_KEYBOARD_DARK_READY" : "CALL_NOTE_KEYBOARD_LIGHT_READY")
      try await Task.sleep(for: .seconds(5))
    }
    window.layoutIfNeeded()
    record(window, name: name)
    if large {
      scroll(window)
      try await Task.sleep(for: .milliseconds(150))
      record(window, name: name + " lower")
    }
  }
  private func textView(in view: UIView) -> UITextView? {
    if let field = view as? UITextView { return field }
    for child in view.subviews { if let field = textView(in: child) { return field } }
    return nil
  }
  private func scroll(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      scroll.setContentOffset(
        CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
    }
    for child in view.subviews { scroll(child) }
  }
  private func record(_ window: UIWindow, name: String) {
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
