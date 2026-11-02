import SwiftUI
import XCTest
@testable import Margaret

@MainActor final class CustomerVisualTests: XCTestCase {
  func testCustomerRecordAndEditorStatesInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        let fixture = CustomerFixture()
        let details = CustomerDetails(workspace: fixture.workspace(), job: fixture.job)
        await details.load()
        try await capture(CustomerRecordView(details: details), name: "Customer read only", dark: dark, large: large)
        let customer = try XCTUnwrap(details.customer)
        try await capture(CustomerEditView(details: details, customer: customer),
          name: "Customer edit unchanged", dark: dark, large: large)
        try await capture(CustomerEditView(details: details, customer: customer),
          name: "Customer edit keyboard", dark: dark, large: large, keyboard: true)
        fixture.loseSaveReply = true
        try await capture(CustomerEditView(details: details, customer: customer),
          name: "Customer save outcome unknown", dark: dark, large: large, prepare: {
            var draft = CustomerDraft(customer)
            draft.name = "Corrected name"
            _ = await details.save(draft)
          })
        let empty = CustomerFixture()
        empty.customer = CustomerRecord(id: "customer", name: "Mary Byrne", email: "", site: "", phone: "", version: 1)
        let emptyDetails = CustomerDetails(workspace: empty.workspace(), job: empty.job)
        try await capture(CustomerRecordView(details: emptyDetails),
          name: "Customer missing contact details", dark: dark, large: large)
        empty.failRead = true
        try await capture(CustomerRecordView(details: emptyDetails),
          name: "Customer read error", dark: dark, large: large)
      }
    }
  }

  private func capture<V: View>(
    _ view: V, name: String, dark: Bool, large: Bool, keyboard: Bool = false,
    prepare: (() async -> Void)? = nil
  ) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView: view.environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer { window.endEditing(true); window.isHidden = true; original?.makeKey() }
    try await Task.sleep(for: .milliseconds(400))
    if keyboard {
      firstField(window)?.becomeFirstResponder()
      try await Task.sleep(for: .milliseconds(350))
    }
    await prepare?()
    try await Task.sleep(for: .milliseconds(80))
    let label = "\(name) \(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    record(window, name: label)
    if large {
      bottom(window)
      try await Task.sleep(for: .milliseconds(80))
      record(window, name: label + " lower")
    }
  }
  private func firstField(_ view: UIView) -> UITextField? {
    if let field = view as? UITextField { return field }
    for child in view.subviews { if let field = firstField(child) { return field } }
    return nil
  }
  private func bottom(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      scroll.setContentOffset(
        CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
    }
    for child in view.subviews { bottom(child) }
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
