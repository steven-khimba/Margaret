import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class DocumentVisualTests: XCTestCase {
  func testLightDocuments() async throws { try await screens(dark: false, large: false) }
  func testDarkDocuments() async throws { try await screens(dark: true, large: false) }
  func testLightAccessibilityDocuments() async throws {
    try await screens(dark: false, large: true)
  }
  func testDarkAccessibilityDocuments() async throws { try await screens(dark: true, large: true) }
  private func screens(dark: Bool, large: Bool) async throws {
    let fixtures = CommercialDocumentTests()
    let record = try JSONDecoder().decode(
      CommercialDocument.self, from: supportingFixture(fixtures))
    let api = fixtureAPI(fixtures)
    let workspace = DocumentWorkspace(api: api, owner: true)
    try await workspace.settings()
    let job = Job(
      id: record.snapshot.context.jobId, title: record.snapshot.jobTitle,
      customer: record.snapshot.customer.name, site: record.snapshot.jobSite, status: "enquiry",
      customerID: record.snapshot.context.customerId, contextVersion: 1, version: 1)
    let input = DocumentWrite(
      document: record, profile: record.snapshot.seller, context: record.snapshot.context)
    try await capture(
      DocumentEditorView(
        workspace: workspace, job: job, editing: nil,
        saved: { _ in }, input: input), name: "Document editor", dark: dark, large: large)
    try await capture(
      DocumentTemplateView(workspace: workspace), name: "PDF style", dark: dark, large: large)
    try await capture(
      DocumentSettingsView(workspace: workspace), name: "Document details", dark: dark,
      large: large)
    try await capture(
      DocumentReviewView(workspace: workspace, documentID: record.id, jobs: [job]),
      name: "Document review", dark: dark, large: large)
    try await capture(
      DocumentPDFView(data: fixtures.fixture("document-preview", ext: "pdf")),
      name: "PDF preview", dark: dark, large: large)
  }
  func testDocumentErrorsDisabledReviewAndKeyboard() async throws {
    let fixtures = CommercialDocumentTests()
    let record = try JSONDecoder().decode(
      CommercialDocument.self, from: fixtures.fixture("commercial-document"))
    let workspace = DocumentWorkspace(api: fixtureAPI(fixtures), owner: false)
    try await workspace.settings()
    for dark in [false, true] {
      try await capture(
        DocumentReviewView(workspace: workspace, documentID: record.id, jobs: []),
        name: "Owner approval disabled", dark: dark, large: false)
      let failed = DocumentWorkspace(
        api: DocumentAPI { _, _, _, _, _ in
          throw URLError(.notConnectedToInternet)
        }, owner: true)
      try await capture(
        DocumentSettingsView(workspace: failed), name: "Business details connection error",
        dark: dark, large: false)
      try await capture(
        DocumentSettingsView(workspace: workspace), name: "Business details read only",
        dark: dark, large: false)
      let owner = DocumentWorkspace(api: fixtureAPI(fixtures), owner: true)
      try await capture(
        DocumentSettingsView(workspace: owner), name: "Business details keyboard",
        dark: dark, large: true, keyboard: true)
      try await capture(
        DocumentTemplateView(workspace: failed), name: "Template connection error",
        dark: dark, large: false)
    }
    for dark in [false, true] {
      try await capture(
        DocumentCreditView(workspace: workspace, invoice: record, saved: { _ in }),
        name: "Full credit note", dark: dark, large: true)
    }
    let job = fixtures.documentJob()
    let input = DocumentWrite(context: try DocumentContext(job: job), profileVersion: 1)
    try await capture(
      DocumentEditorView(
        workspace: workspace, job: job, editing: nil,
        saved: { _ in }, input: input), name: "Editor keyboard", dark: false, large: false,
      keyboard: true)
  }
  func testDocumentListAndJobChooser() async throws {
    let fixtures = CommercialDocumentTests()
    let workspace = DocumentWorkspace(api: fixtureAPI(fixtures), owner: true)
    let store = MargaretStore(session: AuthSession())
    let job = fixtures.documentJob()
    let other = Job(
      id: "other-job", title: job.title, customer: job.customer,
      site: "Dublin 8", status: "enquiry", customerID: "other-customer", contextVersion: 1,
      version: 1)
    store.jobs = [job, other]
    for dark in [false, true] {
      for large in [false, true] {
        try await capture(
          DocumentsView(store: store, workspace: workspace),
          name: "Documents list", dark: dark, large: large)
        XCTAssertEqual(workspace.documents.first?.customerName, "Sample customer")
        XCTAssertNotNil(workspace.profile)
        let empty = DocumentWorkspace(api: fixtureAPI(fixtures, empty: true), owner: true)
        try await capture(
          DocumentsView(store: store, job: job, workspace: empty),
          name: "Job documents empty", dark: dark, large: large)
        try await capture(
          DocumentJobChooser(jobs: [job, other], choose: { _ in }),
          name: "Choose document job", dark: dark, large: large)
      }
    }
  }
  private func fixtureAPI(_ fixtures: CommercialDocumentTests, empty: Bool = false) -> DocumentAPI {
    DocumentAPI { path, _, _, _, _ in
      if path == "api/documents" {
        return try JSONSerialization.data(withJSONObject: [
          "documents": empty
            ? []
            : [
              [
                "id": "document", "kind": "estimate", "status": "draft", "version": 1,
                "number": NSNull(), "customer_name": "Sample customer", "job_title": "Front garden",
                "total": 109244, "currency": "EUR"
              ]
            ], "nextCursor": NSNull()
        ])
      }
      if path == "api/document-profile" { return try fixtures.fixture("document-profile") }
      if path == "api/document-templates" { return try fixtures.fixture("document-templates") }
      if path.hasSuffix("/history") { return Data("[]".utf8) }
      return try self.supportingFixture(fixtures)
    }
  }
  private func supportingFixture(_ fixtures: CommercialDocumentTests) throws -> Data {
    var document = try XCTUnwrap(JSONSerialization.jsonObject(with: fixtures.fixture("commercial-document"))
      as? [String: Any])
    var snapshot = try XCTUnwrap(document["snapshot"] as? [String: Any])
    let bytes = Data("Gate width: 900 mm".utf8)
    snapshot["attachments"] = [["noteId": "fixture-note", "fileId": "fixture-file",
      "name": "Gate measurements.txt", "contentType": "text/plain", "byteCount": bytes.count,
      "hash": NoteFile.fingerprint(bytes)]]
    document["snapshot"] = snapshot
    return try JSONSerialization.data(withJSONObject: document)
  }
  private func capture<V: View>(
    _ view: V, name: String, dark: Bool, large: Bool, keyboard: Bool = false
  ) async throws {
    for _ in 0..<40 where UIApplication.shared.connectedScenes.isEmpty {
      try await Task.sleep(for: .milliseconds(100))
    }
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView: NavigationStack {
        view.environment(\.dynamicTypeSize, large ? .accessibility5 : .large)
      })
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      window.rootViewController = nil
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(450))
    if keyboard {
      firstField(window)?.becomeFirstResponder()
      try await Task.sleep(for: .milliseconds(350))
    }
    let label = name + " \(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    record(window, label)
    bottom(window)
    try await Task.sleep(for: .milliseconds(100))
    record(window, label + " lower")
    window.endEditing(true)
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
  private func record(_ window: UIWindow, _ name: String) {
    window.layoutIfNeeded()
    let bytes = autoreleasepool {
      UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
      }.pngData()
    }
    guard let bytes else {
      XCTFail("Could not record simulator screenshot")
      return
    }
    let attachment = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.png")
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
