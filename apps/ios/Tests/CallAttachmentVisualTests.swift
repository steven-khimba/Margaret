import Photos
import SwiftUI
import XCTest
@testable import Margaret

@MainActor final class CallAttachmentVisualTests: XCTestCase {
  private let job = Job(id: "fixture-job", title: "Garden gate repair", customer: "Sample Customer",
    site: "Sample cottage", status: "enquiry", customerID: "fixture-customer", contextVersion: 1, version: 1)
  func testLightRegular() async throws { try await review(dark: false, large: false) }
  func testDarkRegular() async throws { try await review(dark: true, large: false) }
  func testLightAccessibility() async throws { try await review(dark: false, large: true) }
  func testDarkAccessibility() async throws { try await review(dark: true, large: true) }
  private func makeAPI(hold: @escaping () async throws -> Data) -> VoiceAPI {
    var api = VoiceAPI { [self] path, _, body in
      if path == "api/voice" { return Data(#"{"available":true}"#.utf8) }
      if path.hasSuffix("/end") { return Data(#"{"ended":true}"#.utf8) }
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [job]]) }
      if path.hasPrefix("api/jobs/") { return try JSONEncoder().encode(job) }
      if path == "api/voice/attachments" { return try await hold() }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONSerialization.data(withJSONObject: ["operation": offer.operation,
        "sdp": "v=0 fixture", "expiresAt": (Date().timeIntervalSince1970 + 600) * 1000])
    }
    api.documents = DocumentAPI { _, _, _, _, _ in
      Data(#"""
      {"documents":[{"id":"estimate-fixture","kind":"estimate","status":"draft","version":1,"number":null,
      "customer_name":"Sample Customer","job_title":"Garden gate repair","total":10000,"currency":"EUR"}]}
      """#.utf8)
    }
    return api
  }
  private func review(dark: Bool, large: Bool) async throws {
    var resume: CheckedContinuation<Data, Error>?
    let api = makeAPI { try await withCheckedThrowingContinuation { resume = $0 } }
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: VoiceFixtureTone())
    await call.start()
    transport.onEvent?(.connected)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(rootView: CallView(call: call)
      .environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer { window.isHidden = true; window.rootViewController = nil; original?.makeKey() }
    let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
    try await capture(window, "Call attachment control \(variant)", lower: true)
    let coordinator = call.attachments
    coordinator.bindSavedJob(job)
    coordinator.open()
    let gallery = try photos()
    try await capture(window, "Recent five photos \(variant)")
    try await capture(window, "Photo and file sources \(variant)", lower: true)
    await coordinator.add { LoadedNoteFile(name: "Gate photo.jpg", contentType: "image/jpeg",
      data: try DocumentImage.jpeg(XCTUnwrap(gallery[0].thumbnail))) }
    await coordinator.add { LoadedNoteFile(name: "Measurements.txt", contentType: "text/plain",
      data: Data("Gate width: 900 mm".utf8)) }
    coordinator.caption = "The narrow entrance is on the left."
    try await capture(window, "Selected photo and file \(variant)", lower: true)
    firstTextView(window)?.becomeFirstResponder()
    try await capture(window, "Attachment note keyboard \(variant)", lower: true)
    window.endEditing(true)
    let saving = Task { await coordinator.save() }
    await Task.yield()
    try await capture(window, "Saving attachments \(variant)", lower: true)
    try XCTUnwrap(resume).resume(throwing: VoiceError.connection)
    await saving.value
    try await capture(window, "Attachment save error \(variant)", lower: true)
    await call.end()
    try await Task.sleep(for: .milliseconds(500))
  }
  private func photos() throws -> [RecentCallPhoto] {
    try (0..<5).map { index in
      let image = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 240)).image { context in
        UIColor(white: CGFloat(index + 2) / 8, alpha: 1).setFill()
        context.fill(CGRect(x: 0, y: 0, width: 240, height: 240))
        NSString(string: "Test photo \(index + 1)").draw(at: CGPoint(x: 30, y: 100),
          withAttributes: [.font: UIFont.systemFont(ofSize: 22), .foregroundColor: UIColor.white])
      }
      return RecentCallPhoto(id: "fixture-\(index)", thumbnail: image,
        createdAt: try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-03T12:0\(index):00Z")))
    }
  }
  func testPhotoPermissionStatesRemainUsableWithoutBroadAccess() async throws {
    for state in [RecentCallPhotos.Access.permissionRequired, .denied, .limited] {
      for dark in [false, true] {
      let api = makeAPI { throw VoiceError.connection }
      let coordinator = CallAttachmentCoordinator(api: api, transport: VoiceFixtureTransport())
      coordinator.bindSavedJob(job)
      coordinator.open()
      await coordinator.load()
      let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
      let original = scene.windows.first(where: \.isKeyWindow)
      let window = UIWindow(windowScene: scene)
      window.frame = scene.coordinateSpace.bounds
      window.overrideUserInterfaceStyle = dark ? .dark : .light
      window.rootViewController = UIHostingController(rootView: CallAttachmentPicker(coordinator: coordinator,
        recent: RecentCallPhotos(previewItems: [], previewAccess: state))
        .environment(\.dynamicTypeSize, dark ? .accessibility5 : .large))
      window.makeKeyAndVisible()
      try await capture(window, "Recent photo permission \(state) \(dark ? "dark large" : "light")")
      try await capture(window, "Permission actions \(state) \(dark ? "dark large" : "light")", lower: true)
      window.isHidden = true
      window.rootViewController = nil
      original?.makeKey()
      }
    }
  }
  func testRealPhotoLibraryReturnsOnlyFiveNewestAccessiblePhotos() async throws {
    guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
      throw XCTSkip("Grant the simulator photo permission and seed test photos to run PhotoKit acceptance.")
    }
    let photos = RecentCallPhotos()
    await photos.load()
    XCTAssertEqual(photos.items.count, 5)
    let dates = photos.items.compactMap(\.createdAt)
    XCTAssertEqual(dates, dates.sorted(by: >))
    let first = try XCTUnwrap(photos.items.first)
    let data = try await photos.file(first.id)
    XCTAssertFalse(try CallFileLoader.prepare(data).data.isEmpty)
  }
  func testEstimateAttachmentSheetKeepsTheSavedPDFOpen() async throws {
    let fixtures = CommercialDocumentTests()
    let record = try JSONDecoder().decode(CommercialDocument.self, from: fixtures.fixture("commercial-document"))
    let selected = Job(id: record.snapshot.context.jobId, title: record.snapshot.jobTitle,
      customer: record.snapshot.customer.name, site: record.snapshot.jobSite, status: "enquiry",
      customerID: record.snapshot.context.customerId, contextVersion: 1, version: 1)
    for dark in [false, true] {
      try await estimateSheet(fixtures: fixtures, record: record, selected: selected, dark: dark)
    }
  }
  private func estimateSheet(
    fixtures: CommercialDocumentTests, record: CommercialDocument, selected: Job, dark: Bool
  ) async throws {
    var api = VoiceAPI { path, _, _ in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [selected]]) }
      return try JSONEncoder().encode(selected)
    }
    api.context = .job(selected)
    api.documents = DocumentAPI { path, _, body, _, _ in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [selected]]) }
      if path == "api/document-profile" { return try fixtures.fixture("document-profile") }
      if path == "api/document-templates" { return try fixtures.fixture("document-templates") }
      if path.hasSuffix("/pdf") { return try fixtures.fixture("document-preview", ext: "pdf") }
      if path == "api/documents", body == nil {
        return try JSONSerialization.data(withJSONObject: ["documents": [["id": record.id,
          "kind": "estimate", "status": "draft", "version": 1, "number": NSNull(),
          "customer_name": selected.customer, "job_title": selected.title, "total": 109244, "currency": "EUR"]]])
      }
      return try fixtures.fixture("commercial-document")
    }
    let transport = VoiceFixtureTransport()
    let commercial = VoiceCommercialCoordinator(api: api, transport: transport)
    let proposal = VoiceCommercialCall(id: "estimate", document: .init(kind: "estimate",
      workDescription: "Repair gate", notes: "",
      lines: [.init(description: "Work", quantity: "1", unitPrice: "100")]))
    commercial.receive(proposal, busy: false)
    await commercial.draft?.load()
    XCTAssertNotNil(commercial.draft?.pdf)
    let files = await retainedFiles(api: api, transport: transport, job: selected)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(rootView:
      VoiceCommercialView(coordinator: commercial, call: proposal, attachments: files)
        .environment(\.dynamicTypeSize, dark ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    try await capture(window, "Estimate PDF attachment action \(dark ? "dark large" : "light")")
    files.open(estimate: record)
    try await capture(window, "Existing estimate attachment sheet \(dark ? "dark large" : "light")")
    XCTAssertEqual(files.target, record.id)
    XCTAssertEqual(files.files.count, 1)
    try await capture(window, "Retained estimate files \(dark ? "dark large" : "light")", lower: true)
    files.dismiss()
    try await capture(window, "Return to estimate PDF \(dark ? "dark large" : "light")")
    XCTAssertEqual(commercial.pending?.id, proposal.id)
    window.isHidden = true
    window.rootViewController = nil
    original?.makeKey()
    files.close()
    commercial.close()
  }
  private func retainedFiles(
    api: VoiceAPI, transport: VoiceFixtureTransport, job: Job
  ) async -> CallAttachmentCoordinator {
    let files = CallAttachmentCoordinator(api: api, transport: transport)
    files.bindSavedJob(job)
    files.open()
    await files.load()
    await files.add { LoadedNoteFile(name: "Measurements.txt", contentType: "text/plain", data: Data("900 mm".utf8)) }
    files.caption = "Only estimate the west gate."
    files.dismiss()
    return files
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
  private func firstTextView(_ view: UIView) -> UITextView? {
    if let field = view as? UITextView { return field }
    for child in view.subviews { if let field = firstTextView(child) { return field } }
    return nil
  }
}

@MainActor extension CallAttachmentVisualTests {
  func testUnavailableEstimateNeedsExplicitDestinationChange() async throws {
    let fixtures = CommercialDocumentTests()
    let record = try JSONDecoder().decode(CommercialDocument.self, from: fixtures.fixture("commercial-document"))
    let selected = Job(id: record.snapshot.context.jobId, title: record.snapshot.jobTitle,
      customer: record.snapshot.customer.name, site: record.snapshot.jobSite, status: "enquiry",
      customerID: record.snapshot.context.customerId, contextVersion: 1, version: 1)
    var api = VoiceAPI { path, _, _ in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [selected]]) }
      return try JSONEncoder().encode(selected)
    }
    api.documents = DocumentAPI { _, _, _, _, _ in
      var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: fixtures.fixture("commercial-document"))
        as? [String: Any])
      raw["status"] = "approved"
      return try JSONSerialization.data(withJSONObject: raw)
    }
    for dark in [false, true] { try await unavailableEstimate(api: api, record: record, dark: dark) }
  }
  private func unavailableEstimate(api: VoiceAPI, record: CommercialDocument, dark: Bool) async throws {
    let files = CallAttachmentCoordinator(api: api, transport: VoiceFixtureTransport())
    files.open(estimate: record)
    await files.load()
    await files.add { LoadedNoteFile(name: "Measurements.txt", contentType: "text/plain", data: Data("900 mm".utf8)) }
    XCTAssertFalse(files.canSave)
    XCTAssertNotNil(files.error)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(rootView: CallAttachmentPicker(coordinator: files,
      recent: RecentCallPhotos(previewItems: [], previewAccess: .denied))
      .environment(\.dynamicTypeSize, dark ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer { window.isHidden = true; window.rootViewController = nil; original?.makeKey() }
    let variant = dark ? "dark large" : "light"
    try await capture(window, "Unavailable estimate \(variant)")
    try await capture(window, "Blocked estimate save \(variant)", lower: true)
    files.target = "note"
    try await capture(window, "Explicitly choose job note \(variant)", lower: true)
    XCTAssertTrue(files.canSave)
    XCTAssertNil(files.error)
  }
}
