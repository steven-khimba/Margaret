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
      case "api/document-templates/margaret-standard-v1/activate":
        let raw = try JSONSerialization.jsonObject(with: fixtures.fixture("document-templates")) as? [String: Any]
        var pref = try XCTUnwrap(raw?["preference"] as? [String: Any])
        pref["confirmed"] = true
        return try JSONSerialization.data(withJSONObject: pref)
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
      XCTAssertTrue(reported.isEmpty)
      draft.appeared(key: draft.reviewKey)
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
  func testSpokenReviewBindsVisiblePDFAndPersistsOnlyExplicitLayoutAcceptance() async throws {
    for keep in [false, true] {
      requests = []
      let transport = VoiceFixtureTransport()
      var voice = VoiceAPI { _, _, _ in Data() }
      voice.documents = api()
      voice.context = .job(job)
      voice.documentOwner = true
      let coordinator = VoiceCommercialCoordinator(api: voice, transport: transport)
      coordinator.receive(.init(id: "prepare", document: .init(kind: "estimate", workDescription: "Repair",
        notes: "", lines: [.init(description: "Work", quantity: "1", unitPrice: "100")])), busy: false)
      XCTAssertFalse(coordinator.showReview)
      let draft = try XCTUnwrap(coordinator.draft)
      await draft.load()
      let key = try XCTUnwrap(draft.reviewKey)
      await coordinator.finishPDF(.init(id: "early", key: key, keepLayout: true), blocked: false)
      XCTAssertNotNil(coordinator.pending)
      draft.appeared(key: key)
      XCTAssertEqual(transport.results.last?.askLayout, true)
      await coordinator.finishPDF(.init(id: "wrong", key: "previous", keepLayout: true), blocked: false)
      await coordinator.finishPDF(.init(id: "nested", key: key, keepLayout: true), blocked: true)
      XCTAssertNotNil(coordinator.pending)
      let review = VoicePDFReview(id: "accept", key: key, keepLayout: keep)
      await coordinator.finishPDF(review, blocked: false)
      await coordinator.finishPDF(review, blocked: false)
      XCTAssertNil(coordinator.pending)
      XCTAssertEqual(requests.filter { $0.path.hasSuffix("/activate") }.count, keep ? 1 : 0)
      XCTAssertEqual(transport.results.last?.status,
        keep ? "pdf_review_closed_layout_saved" : "pdf_review_closed_draft_only")
      XCTAssertFalse(transport.closed)
    }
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
    draft.appeared(key: draft.reviewKey)
    XCTAssertEqual(transport.results.count, 1)
    coordinator.close()
    XCTAssertNotNil(coordinator.pending)
    XCTAssertNotNil(coordinator.draft?.pdf)
    coordinator.finish(status: "closed")
    XCTAssertNil(coordinator.pending)
    XCTAssertEqual(transport.results.count, 1)
  }
}

extension VoiceDocumentDraftTests {
  func testConcurrentChangeReloadsCurrentPDFWithoutRepeatingSave() async throws {
    let base = api()
    let data = try fixtures.fixture("commercial-document")
    let original = try JSONDecoder().decode(CommercialDocument.self, from: data)
    var pdfVersions: [String?] = []
    let changed = DocumentAPI { path, method, bytes, kind, query in
      if path.hasSuffix("/pdf") {
        pdfVersions.append(query.first(where: { $0.name == "version" })?.value)
        if pdfVersions.count == 1 { throw DocumentServiceFailure(status: 409, message: "Changed") }
      } else if path == "api/documents/" + original.id {
        var fresh = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fresh["version"] = original.version + 1
        return try JSONSerialization.data(withJSONObject: fresh)
      }
      return try await base.raw(path, method, bytes, kind, query)
    }
    let draft = VoiceDocumentDraft(workspace: DocumentWorkspace(api: changed, owner: true), context: .job(job),
      details: .init(kind: "estimate", workDescription: "Work", notes: "",
        lines: [.init(description: "Work", quantity: "1", unitPrice: "400")]))
    await draft.load()
    XCTAssertNil(draft.pdf)
    XCTAssertEqual(draft.retryTitle, "Reload draft")
    await draft.retry()
    XCTAssertNotNil(draft.pdf)
    XCTAssertEqual(pdfVersions, [String(original.version), String(original.version + 1)])
    XCTAssertEqual(requests.filter { $0.method == "POST" }.count, 1)
  }
  func testWholeJobPriceGoesToPDFAndUnknownRateQuantityStaysInConversation() async throws {
    var voice = VoiceAPI { _, _, _ in Data() }
    voice.documents = api()
    voice.context = .job(job)
    let transport = VoiceFixtureTransport()
    let coordinator = VoiceCommercialCoordinator(api: voice, transport: transport)
    func propose(_ basis: String, _ id: String) throws {
      let details = try JSONSerialization.data(withJSONObject: ["kind": "estimate", "workDescription": "Remove stumps",
        "notes": "", "lines": [["description": "Stump removal", "unitPrice": "400",
          "quantity": NSNull(), "pricingBasis": basis]]])
      let item = try XCTUnwrap(String(data: details, encoding: .utf8))
      let event = try JSONSerialization.data(withJSONObject: ["type": "response.event",
        "event": ["type": "response.output_item.done", "item": ["type": "function_call", "name": "prepare_document",
          "call_id": id, "arguments": item]]])
      let call = try XCTUnwrap(VoiceWireEvent.decode(event)?.commercialCall)
      coordinator.receive(call, busy: false)
    }
    try propose("unit_rate", "unknown")
    XCTAssertNil(coordinator.pending)
    XCTAssertEqual(transport.results.last?.status, "draft_not_saved_ask_for_quantity_for_line_1")
    XCTAssertTrue(requests.isEmpty)
    try propose("fixed_job", "fixed")
    let draft = try XCTUnwrap(coordinator.draft)
    await draft.load()
    XCTAssertNil(draft.editor)
    XCTAssertNotNil(draft.pdf)
    let data = try XCTUnwrap(requests.first(where: { $0.method == "POST" })?.body)
    let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let lines = try XCTUnwrap(body["lines"] as? [[String: Any]])
    XCTAssertEqual(lines.first?["quantity"] as? String, "1")
    XCTAssertEqual(lines.first?["unitPrice"] as? String, "400")
  }

  func testSpokenCorrectionRetriesSameVersionAndReopensSameDraft() async throws {
    let record = try fixtures.fixture("commercial-document")
    let original = try JSONDecoder().decode(CommercialDocument.self, from: record)
    let context = original.snapshot.context
    let selected = Job(id: context.jobId, title: "Example", customer: "Example", site: "Sample site",
      status: "enquiry", customerID: context.customerId, contextVersion: context.contextVersion,
      version: context.jobVersion)
    var patches: [[String: Any]] = []
    let documents = revisionAPI(record: record, original: original, selected: selected) { body in
      patches.append(body)
      return patches.count
    }
    let transport = VoiceFixtureTransport()
    var voice = VoiceAPI { _, _, _ in Data() }
    voice.documents = documents
    voice.context = .job(selected)
    let coordinator = VoiceCommercialCoordinator(api: voice, transport: transport)
    coordinator.receive(.init(id: "create", document: .init(kind: "estimate", workDescription: "Sample work",
      notes: "", lines: [.init(description: "Work", quantity: "1", unitPrice: "400")])), busy: false)
    let draft = try XCTUnwrap(coordinator.draft)
    await draft.load()
    let key = try XCTUnwrap(draft.reviewKey)
    let change = VoiceDraftRevision(id: "correction", key: key, lineNumber: 1, unitPrice: "450")
    let early = await draft.revise(change)
    XCTAssertEqual(early, "no_matching_pdf_or_valid_line_change")
    draft.appeared(key: key)
    await coordinator.revisePDF(change, blocked: false)
    XCTAssertEqual(transport.results.last?.status, "revision_unconfirmed_check_in_call_retry")
    XCTAssertNil(draft.pdf)
    await draft.retry()
    XCTAssertNotNil(draft.pdf)
    XCTAssertNotEqual(draft.reviewKey, key)
    XCTAssertEqual(draft.document?.id, original.id)
    try checkRetriedPatch(patches, original: original)
    draft.appeared(key: draft.reviewKey)
    let currentKey = try XCTUnwrap(draft.visibleReviewKey)
    let next = VoiceDraftRevision(id: "second", key: currentKey, lineNumber: 1, description: "Revised description")
    let blocked = VoiceDraftRevision(id: "busy", key: currentKey, lineNumber: 1, unitPrice: "500")
    await coordinator.revisePDF(blocked, blocked: true)
    XCTAssertEqual(patches.count, 2)
    await coordinator.revisePDF(next, blocked: false)
    XCTAssertEqual(draft.document?.snapshot.lines.first?.description, "Revised description")
    XCTAssertFalse(transport.resultIDs.contains("second"))
    draft.appeared(key: draft.reviewKey)
    XCTAssertEqual(transport.resultIDs.last, "second")
    XCTAssertEqual(transport.results.last?.reviewKey, draft.visibleReviewKey)
    XCTAssertNotEqual(transport.results.last?.reviewKey, currentKey)
  }

  private func checkRetriedPatch(_ patches: [[String: Any]], original: CommercialDocument) throws {
    XCTAssertEqual(patches.count, 2)
    XCTAssertEqual(patches.first as NSDictionary?, patches.last as NSDictionary?)
    XCTAssertEqual(patches.first?["contentHash"] as? String, original.contentHash)
    let input = try XCTUnwrap(patches.first?["input"] as? [String: Any])
    let lines = try XCTUnwrap(input["lines"] as? [[String: Any]])
    XCTAssertEqual(lines.first?["unitPrice"] as? String, "450")
    XCTAssertEqual(lines.first?["taxBps"] as? Int, original.snapshot.lines.first?.taxBps)
    XCTAssertEqual(input["notes"] as? String, original.snapshot.notes)
  }

  private func revisionAPI(
    record: Data, original: CommercialDocument, selected: Job, didPatch: @escaping ([String: Any]) -> Int
  ) -> DocumentAPI {
    let base = api()
    return DocumentAPI { path, method, data, kind, query in
      if path == "api/bootstrap" { return try JSONEncoder().encode(["jobs": [selected]]) }
      if method == "PATCH" {
        XCTAssertEqual(path, "api/documents/" + original.id)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(data)) as? [String: Any])
        if didPatch(body) == 1 { throw VoiceError.connection }
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: record) as? [String: Any])
        let version = try XCTUnwrap(body["version"] as? Int)
        saved["version"] = version + 1
        var snapshot = try XCTUnwrap(saved["snapshot"] as? [String: Any])
        var lines = try XCTUnwrap(snapshot["lines"] as? [[String: Any]])
        let payload = try XCTUnwrap(body["input"] as? [String: Any])
        let sent = try XCTUnwrap((payload["lines"] as? [[String: Any]])?.first)
        lines[0]["unitMinor"] = 45000
        lines[0]["description"] = sent["description"]
        snapshot["lines"] = lines
        saved["snapshot"] = snapshot
        return try JSONSerialization.data(withJSONObject: saved)
      }
      return try await base.raw(path, method, data, kind, query)
    }
  }
}
