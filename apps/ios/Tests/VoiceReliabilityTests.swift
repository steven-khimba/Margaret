import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class VoiceReliabilityTests: XCTestCase {
  private var time = 0
  private func fragment(_ text: String) -> VoiceInputFragment {
    time += 250
    return .init(id: UUID().uuidString, text: text, startMs: time, endMs: time + 200)
  }
  func testReciprocalFarewellEndsOnceWithoutDelegatedTool() async throws {
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: VoiceAPI { path, _, body in
      if path == "api/voice" { return Data(#"{"available":true}"#.utf8) }
      if path.hasSuffix("/end") { return Data(#"{"ended":true}"#.utf8) }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONSerialization.data(withJSONObject: ["operation": offer.operation, "sdp": "fixture",
        "expiresAt": (Date().timeIntervalSince1970 + 600) * 1000])
    }, transport: transport, tone: VoiceFixtureTone())
    await call.start()
    transport.onEvent?(.connected)
    for _ in 0..<20 where call.phase != .connected { await Task.yield() }
    transport.onEvent?(.inputFragment(fragment("That’s all. Thanks a lot.")))
    transport.onEvent?(.inputFragment(fragment(" Bye-bye.")))
    transport.onEvent?(.assistantFragment(fragment("Bye,")))
    transport.onEvent?(.assistantFragment(fragment(" talk soon.")))
    try await Task.sleep(for: .milliseconds(1400))
    XCTAssertTrue(call.endedByMargaret)
    XCTAssertTrue(transport.closed)
    await call.end()
  }
  func testQuotedAndContinuedFarewellsAndUnrelatedYesAreInert() {
    var exchange = VoiceExchange()
    exchange.append(fragment("The customer said bye-bye"), from: .caller, reviewKey: nil)
    exchange.append(fragment("Bye, talk soon."), from: .assistant, reviewKey: nil)
    XCTAssertNil(exchange.action)
    exchange.append(fragment("Bye-bye"), from: .caller, reviewKey: nil)
    exchange.append(fragment("Bye, talk soon."), from: .assistant, reviewKey: nil)
    XCTAssertEqual(exchange.action, .endCall)
    exchange.append(fragment("Wait, one more job."), from: .caller, reviewKey: nil)
    XCTAssertNil(exchange.action)
    let question = "Does this look right, and should I keep this layout for next time?"
    exchange.append(fragment(question), from: .assistant, reviewKey: "old")
    exchange.append(fragment("Yes."), from: .caller, reviewKey: "new")
    XCTAssertNil(exchange.action)
    exchange.append(fragment("Is the price correct?"), from: .assistant, reviewKey: "new")
    exchange.append(fragment("Yes."), from: .caller, reviewKey: "new")
    XCTAssertNil(exchange.action)
    exchange.append(fragment(question), from: .assistant, reviewKey: "new")
    exchange.append(fragment("Alright, yeah, that’s fine."), from: .caller, reviewKey: "new")
    XCTAssertEqual(exchange.action, .keepLayout("new"))
    exchange.append(fragment(" actually use the other layout"), from: .caller, reviewKey: "new")
    XCTAssertNil(exchange.action)
  }
  func testSpokenLayoutAcceptancePersistsOnceAndClosesOnlyAfterConfirmation() async throws {
    let fixtures = VoiceDocumentDraftTests()
    let transport = VoiceFixtureTransport()
    var voice = VoiceAPI { path, _, body in
      if path == "api/voice" { return Data(#"{"available":true}"#.utf8) }
      if path.hasSuffix("/end") { return Data(#"{"ended":true}"#.utf8) }
      let offer = try XCTUnwrap(body as? VoiceOffer)
      return try JSONSerialization.data(withJSONObject: ["operation": offer.operation, "sdp": "fixture",
        "expiresAt": (Date().timeIntervalSince1970 + 600) * 1000])
    }
    let base = fixtures.api()
    var attempts = 0
    voice.documents = DocumentAPI { path, method, bytes, kind, query in
      if path.hasSuffix("/activate") {
        attempts += 1
        if attempts == 1 { throw VoiceError.connection }
      }
      return try await base.raw(path, method, bytes, kind, query)
    }
    voice.documentOwner = true
    voice.context = .job(fixtures.job)
    let call = VoiceSession(api: voice, transport: transport, tone: VoiceFixtureTone())
    await call.start()
    transport.onEvent?(.connected)
    for _ in 0..<20 where call.phase != .connected { await Task.yield() }
    transport.onEvent?(.commercial(.init(id: "prepare", document: .init(kind: "estimate",
      workDescription: "Work", notes: "", lines: [.init(description: "Work", quantity: "1", unitPrice: "100")]))))
    let draft = try XCTUnwrap(call.commercial.draft)
    await draft.load()
    let key = try XCTUnwrap(draft.reviewKey)
    draft.appeared(key: key)
    let question = "Does this look right, and should I keep this layout for next time?"
    transport.onEvent?(.assistantFragment(fragment(question)))
    transport.onEvent?(.inputFragment(fragment("Alright, yeah, that’s fine.")))
    transport.onEvent?(.assistantFragment(fragment("Grand, noting that.")))
    try await Task.sleep(for: .milliseconds(1350))
    XCTAssertEqual(attempts, 1)
    XCTAssertNotNil(call.commercial.layoutError)
    XCTAssertNotNil(call.commercial.draft?.pdf)
    await call.commercial.keepVisibleLayout(key: key, blocked: false)
    XCTAssertNil(call.commercial.pending)
    await call.commercial.finishPDF(.init(id: "late", key: key, keepLayout: true), blocked: false)
    XCTAssertEqual(attempts, 2)
    XCTAssertEqual(transport.results.last?.status, "pdf_review_closed_layout_saved")
    XCTAssertTrue(draft.workspace.preference?.confirmed == true)
    await call.end()
  }

  func testCorrectionWithOnlyVATCanUseTheStoredDefaultWithoutInventingARate() async throws {
    let fixtures = VoiceDocumentDraftTests()
    let raw = try fixtures.fixtures.fixture("commercial-document")
    let original = try JSONDecoder().decode(CommercialDocument.self, from: raw)
    var input = DocumentWrite(document: original, profile: original.snapshot.seller, context: original.snapshot.context)
    input.lines[0].taxBps = 0
    let change = VoiceDraftRevision(id: "correct", key: "preview", lineNumber: 1, requiresVat: true)
    XCTAssertNotNil(change.apply(to: input))
    input.lines[0].taxBps = 1350
    XCTAssertNil(change.apply(to: input))
  }
  func testPlusVATStopsBeforeWriteAndResumesOnlyWithConfiguredOwnerRate() async throws {
    let fixtures = VoiceDocumentDraftTests()
    let base = fixtures.api()
    var profile = try JSONDecoder().decode(DocumentProfile.self, from: fixtures.fixtures.fixture("document-profile"))
    profile.vatStatus = "unconfigured"
    profile.defaultTaxBps = 0
    let documents = DocumentAPI { path, method, bytes, kind, query in
      if path == "api/document-profile" { return try JSONEncoder().encode(profile) }
      return try await base.raw(path, method, bytes, kind, query)
    }
    let workspace = DocumentWorkspace(api: documents, owner: true)
    let draft = VoiceDocumentDraft(workspace: workspace, context: .job(fixtures.job),
      details: .init(kind: "estimate", workDescription: "Mow lawn", notes: "",
        lines: [.init(description: "Mowing", quantity: "1", unitPrice: "100")], requiresVat: true))
    var statuses: [String] = []
    draft.reported = { statuses.append($0) }
    await draft.load()
    await draft.resumeAfterVATSetup()
    XCTAssertNil(draft.document)
    XCTAssertEqual(statuses, ["vat_setup_required_nothing_saved"])
    XCTAssertFalse(fixtures.requests.contains { $0.method == "POST" })
    try await captureVAT(draft)
    profile.vatStatus = "registered"
    profile.defaultTaxBps = 1350
    profile.version += 1
    workspace.profile = profile
    await draft.resumeAfterVATSetup()
    XCTAssertNotNil(draft.pdf)
    XCTAssertEqual(fixtures.requests.filter { $0.method == "POST" }.count, 1)
  }
  private func captureVAT(_ draft: VoiceDocumentDraft) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    defer { window.isHidden = true; original?.makeKey() }
    for dark in [false, true] {
      window.overrideUserInterfaceStyle = dark ? .dark : .light
      window.rootViewController = UIHostingController(rootView:
        VoiceDocumentView(draft: draft, close: {}).environment(\.dynamicTypeSize, dark ? .accessibility5 : .large))
      window.makeKeyAndVisible()
      try await Task.sleep(for: .milliseconds(350))
      let shot = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
      })
      shot.name = dark ? "VAT dark accessibility" : "VAT light"
      shot.lifetime = .keepAlways
      add(shot)
    }
  }
}
