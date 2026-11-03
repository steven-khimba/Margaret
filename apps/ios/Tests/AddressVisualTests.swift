import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class AddressVisualTests: XCTestCase {
  private let address = "Leinster House\nKildare Street\nDublin 2\nD02 XR20\nIreland"
  func testReloadedAddressUpdatesTheEircodeFieldWithoutChangingCustomer() async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    let model = ReloadedAddress()
    let lookup = AddressLookupState()
    window.frame = scene.coordinateSpace.bounds
    window.rootViewController = UIHostingController(
      rootView:
        ReloadedAddressPreview(model: model, lookup: lookup))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(200))
    let code = try XCTUnwrap(textField(in: window))
    XCTAssertEqual(code.text, "D02 XR20")
    model.site = "Other house, Other street, D6W AC12"
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertEqual(code.text, "D6W AC12")
    model.site = "Manual address without a code"
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertEqual(code.text, "")
  }
  private func textField(in view: UIView) -> UITextField? {
    // SwiftUI puts the accessibility label on its wrapper. This preview has one UIKit text field.
    if let field = view as? UITextField { return field }
    return view.subviews.lazy.compactMap { self.textField(in: $0) }.first
  }
  func testAddressSheetsAndNewJobInLightDarkAndLargeText() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
        let job = Job(
          id: "address-visual", title: "Paint gate", customer: "Public venue", site: address,
          status: "enquiry", customerID: "address-customer", contextVersion: 1, version: 1)
        let store = fixture(job: job)
        try await capture(
          JobView(store: store, job: job, customerExpanded: true),
          name: "Job address row \(variant)", dark: dark,
          large: large)
        try await capture(
          JobAddressView(store: store, job: job), name: "Saved address \(variant)", dark: dark,
          large: large)
        try await capture(
          JobAddressView(store: fixture(job: job, failed: true), job: job),
          name: "Address load failure \(variant)", dark: dark, large: large)
        try await capture(
          EnquiryView(store: store, onCreated: { _ in }), name: "New job address \(variant)",
          dark: dark, large: large)
        store.memory.enquiry = EnquiryDraft()
        for state in ["success", "failure", "busy", "saving"] {
          let lookup = AddressLookupState()
          let host = AddressPreview(
            address: state == "success" || state == "saving" ? address : "",
            lookup: lookup, saving: state == "saving")
          if state == "success" {
            lookup.start(
              code: "D02 XR20",
              resolver: EircodeLookup(fetch: { _ in
                [AddressCandidate(address: self.address, countryCode: "IE")]
              }), apply: { _ in })
          } else if state != "saving" {
            lookup.start(
              code: "D02 XR20",
              resolver: EircodeLookup(fetch: { _ in
                if state == "busy" { try await Task.sleep(for: .seconds(5)) }
                throw AddressLookupError.unavailable
              }), apply: { _ in })
          }
          try await capture(host, name: "Lookup \(state) \(variant)", dark: dark, large: large)
          lookup.cancel()
        }
      }
    }
  }
  private func fixture(job: Job, failed: Bool = false) -> MargaretStore {
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        if failed { throw URLError(.notConnectedToInternet) }
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        if url.lastPathComponent == "customers" { return (Data("[]".utf8), response) }
        var json = try XCTUnwrap(String(data: JSONEncoder().encode(job), encoding: .utf8))
        json.removeLast()
        json += ",\"notes\":[]}"
        return (Data(json.utf8), response)
      })
    let store = MargaretStore(session: session)
    store.jobs = [job]
    return store
  }
  private func capture<Content: View>(_ view: Content, name: String, dark: Bool, large: Bool)
    async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView: view.environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(650))
    record(window, name: name)
    scrollToBottom(window)
    try await Task.sleep(for: .milliseconds(150))
    record(window, name: name + " lower")
  }
  private func scrollToBottom(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      scroll.setContentOffset(
        CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
    }
    for child in view.subviews { scrollToBottom(child) }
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

@MainActor @Observable private final class ReloadedAddress {
  var site = "Leinster House, Kildare Street, D02 XR20"
}
private struct ReloadedAddressPreview: View {
  @Bindable var model: ReloadedAddress
  let lookup: AddressLookupState
  @FocusState private var focus: AddressFocus?
  var body: some View {
    AddressFields(site: $model.site, identity: "same-customer", focus: $focus, lookup: lookup)
  }
}

private struct AddressPreview: View {
  @State var address: String
  let lookup: AddressLookupState
  var saving = false
  @FocusState private var focus: AddressFocus?
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Job address", close: {})
      MargaretPage {
        AddressFields(
          site: $address, identity: "preview", focus: $focus, lookup: lookup,
          saving: saving, canSave: !address.isEmpty, save: {}
        )
        .disabled(saving)
      }
    }
    .background(MargaretTheme.ground).foregroundStyle(MargaretTheme.ink)
  }
}
