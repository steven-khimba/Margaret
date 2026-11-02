import XCTest

@testable import Margaret

@MainActor final class VoiceDocumentDraftTests: XCTestCase {
  let fixtures = CommercialDocumentTests()
  struct Request { let path: String; let method: String; let body: Data? }
  var requests: [Request] = []
  var failSave = false
  var failPDF = false
  var holdSave: (() async throws -> Void)?
  var job: Job { fixtures.documentJob() }
  func api() -> DocumentAPI {
    DocumentAPI { [self] path, method, body, _, _ in
      requests.append(Request(path: path, method: method, body: body))
      switch path {
      case "api/document-profile": return try fixtures.fixture("document-profile")
      case "api/document-templates": return try fixtures.fixture("document-templates")
      case "api/bootstrap": return try JSONEncoder().encode(["jobs": [job]])
      case "api/documents":
        try await holdSave?()
        if failSave { throw VoiceError.connection }
        return try fixtures.fixture("commercial-document")
      default:
        guard path.hasSuffix("/pdf"), method == "GET" else {
          XCTFail("Unexpected document action \(method) \(path)")
          throw VoiceError.connection
        }
        if failPDF { throw VoiceError.connection }
        return try fixtures.fixture("document-preview", ext: "pdf")
      }
    }
  }
  func flow(kind: String = "invoice", pinned: Bool = true, price: String? = "100.00")
    -> VoiceDocumentDraft {
    VoiceDocumentDraft(
      workspace: DocumentWorkspace(api: api(), owner: true),
      context: pinned ? .job(job) : LearningSelection(),
      details: VoiceDocumentDetails(
        kind: kind, workDescription: "Repair gate", notes: "",
        lines: [VoiceDocumentLine(description: "Work", quantity: "1.5", unitPrice: price)]))
  }
  func testCompleteInvoiceAndEstimateSaveWithoutApprovalAndOpenPDF() async throws {
    for kind in ["invoice", "estimate"] {
      requests = []
      let draft = flow(kind: kind)
      var reported: [String] = []
      draft.reported = { reported.append($0) }
      await draft.load()
      XCTAssertEqual(draft.document?.status, "draft")
      XCTAssertNotNil(draft.pdf)
      XCTAssertNil(draft.editor)
      XCTAssertEqual(reported, ["draft_saved_pdf_displayed"])
      let writes = requests.filter { $0.method == "POST" }
      XCTAssertEqual(writes.count, 1)
      let payload = try XCTUnwrap(writes.first?.body)
      let input = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
      XCTAssertEqual(input["kind"] as? String, kind)
      let lines = try XCTUnwrap(input["lines"] as? [[String: Any]])
      XCTAssertEqual(lines.first?["unitPrice"] as? String, "100.00")
      XCTAssertTrue(lines.first?["taxBps"] is NSNull)
      XCTAssertFalse(requests.contains { $0.path.contains("approve") })
      await draft.load()
      await draft.choose(job)
      XCTAssertEqual(requests.filter { $0.method == "POST" }.count, 1)
    }
  }
  func testMissingPriceNeedsEntryAndUnpinnedJobNeedsSelection() async {
    let incomplete = flow(price: nil)
    await incomplete.load()
    XCTAssertNotNil(incomplete.editor)
    XCTAssertNil(incomplete.document)
    XCTAssertFalse(requests.contains { $0.method == "POST" })
    let unpinned = flow(pinned: false)
    await unpinned.load()
    XCTAssertNil(unpinned.document)
    XCTAssertFalse(requests.contains { $0.method == "POST" })
    await unpinned.choose(job)
    XCTAssertNotNil(unpinned.pdf)
  }
  func testLostSaveReplyRetriesExactOperationAndPDFRetryDoesNotResave() async throws {
    failSave = true
    let draft = flow()
    await draft.load()
    XCTAssertNil(draft.document)
    XCTAssertNotNil(draft.error)
    failSave = false
    failPDF = true
    await draft.retry()
    XCTAssertNotNil(draft.document)
    XCTAssertNil(draft.pdf)
    let payloads = requests.filter { $0.method == "POST" }.compactMap { $0.body }
    XCTAssertEqual(payloads.count, 2)
    let first = try XCTUnwrap(payloads.first)
    let last = try XCTUnwrap(payloads.last)
    let one = try XCTUnwrap(JSONSerialization.jsonObject(with: first) as? NSDictionary)
    let two = try XCTUnwrap(JSONSerialization.jsonObject(with: last) as? NSDictionary)
    XCTAssertEqual(one, two)
    failPDF = false
    await draft.retry()
    XCTAssertNotNil(draft.pdf)
    XCTAssertEqual(requests.filter { $0.method == "POST" }.count, 2)
  }
  func testPinnedCustomerCannotAutomaticallySaveForAnotherJob() async {
    var selected = LearningSelection.job(job)
    selected.customerId = "different-customer"
    let draft = VoiceDocumentDraft(
      workspace: DocumentWorkspace(api: api(), owner: true), context: selected,
      details: VoiceDocumentDetails(
        kind: "invoice", workDescription: "", notes: "",
        lines: [VoiceDocumentLine(description: "Work", quantity: "1", unitPrice: "100")]))
    await draft.load()
    XCTAssertNotNil(draft.error)
    XCTAssertFalse(requests.contains { $0.method == "POST" })
  }
  func testHangupKeepsSavedPDFVisibleAndDoesNotReplyToClosedTransport() async throws {
    let transport = VoiceFixtureTransport()
    var voice = VoiceAPI { _, _, _ in Data() }
    voice.documents = api()
    voice.context = .job(job)
    let coordinator = VoiceCommercialCoordinator(api: voice, transport: transport)
    coordinator.receive(
      VoiceCommercialCall(
        id: "draft",
        document: VoiceDocumentDetails(
          kind: "estimate", workDescription: "", notes: "",
          lines: [VoiceDocumentLine(description: "Work", quantity: "1", unitPrice: "100")])),
      busy: false)
    let draft = try XCTUnwrap(coordinator.draft)
    await draft.load()
    XCTAssertEqual(transport.results.count, 1)
    coordinator.close()
    XCTAssertNotNil(coordinator.pending)
    XCTAssertNotNil(coordinator.draft?.pdf)
    coordinator.finish(status: "closed")
    XCTAssertNil(coordinator.pending)
    XCTAssertEqual(transport.results.count, 1)
  }
}
