import CryptoKit
import PDFKit
import XCTest

@testable import Margaret

private func documentListData(_ customer: String) throws -> Data {
  try JSONSerialization.data(withJSONObject: [
    "documents": [
      [
        "id": customer, "kind": "estimate",
        "status": "draft", "version": 1, "number": NSNull(), "customer_name": customer,
        "job_title": "Work", "total": 100, "currency": "EUR"
      ]
    ], "nextCursor": NSNull()
  ])
}

@MainActor final class CommercialDocumentTests: XCTestCase {
  func testDraftEncodingIncludesRequiredNullsAndUsesDecimalStrings() throws {
    let job = documentJob()
    var input = DocumentWrite(context: try DocumentContext(job: job), profileVersion: 1)
    input.lines = [DocumentLineInput(description: "Work", quantity: "1.125", unitPrice: "19.99")]
    let data = try JSONEncoder().encode(input)
    let dictionary = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertTrue(dictionary["templateId"] is NSNull)
    XCTAssertTrue(dictionary["sourceDocumentId"] is NSNull)
    XCTAssertTrue(dictionary["supplyDate"] is NSNull)
    let lines = try XCTUnwrap(dictionary["lines"] as? [[String: Any]])
    XCTAssertEqual(lines.first?["unitPrice"] as? String, "19.99")
    XCTAssertEqual(lines.first?["quantity"] as? String, "1.125")
    XCTAssertTrue(lines.first?["taxBps"] is NSNull)
    XCTAssertNil(lines.first?["id"])
  }
  func testPDFVerificationRejectsChangedBytesAndPreservesOriginal() async throws {
    let original = try fixture("document-preview", ext: "pdf")
    let hash = SHA256.hash(data: original).map { String(format: "%02x", $0) }.joined()
    let api = DocumentAPI { _, _, _, _, _ in original }
    let verified = try await api.pdf("fixture", hash: hash)
    XCTAssertEqual(verified, original)
    do {
      _ = try await api.pdf("fixture", hash: String(repeating: "0", count: 64))
      XCTFail("Changed fingerprint accepted")
    } catch DocumentFailure.invalidPDF {}
    XCTAssertNotNil(PDFDocument(data: original))
  }
  func testPDFVerificationRejectsUnreadablePDFWithValidHeader() async throws {
    let api = DocumentAPI { _, _, _, _, _ in Data("%PDF-1.7\ntruncated".utf8) }
    do {
      _ = try await api.pdf("fixture")
      XCTFail("Unreadable PDF accepted")
    } catch DocumentFailure.invalidPDF {}
  }
  func testCommercialCallsRequireCompletedItemsAndBoundArguments() throws {
    let arguments =
      #"{"kind":"invoice","workDescription":"Repair gate","notes":"","lines":["#
      + #"{"description":"Work","quantity":"1.5","unitPrice":"100.00"}]}"#
    let data = try JSONSerialization.data(withJSONObject: [
      "type": "response.event",
      "event": [
        "type": "response.output_item.done",
        "item": [
          "type": "function_call", "name": "prepare_document", "call_id": "one",
          "arguments": arguments
        ]
      ]
    ])
    let event = try XCTUnwrap(VoiceWireEvent.decode(data))
    XCTAssertEqual(event.commercialCall?.document?.lines.first?.unitPrice, "100.00")
    let text = try XCTUnwrap(String(data: data, encoding: .utf8))
    let delta = text.replacingOccurrences(
      of: "response.output_item.done", with: "response.function_call_arguments.done")
    XCTAssertNil(VoiceWireEvent.decode(Data(delta.utf8))?.commercialCall)
    XCTAssertNil(VoiceWireEvent.decode(Data(String(repeating: "x", count: 32_769).utf8)))
  }
  func testTemplateEditsPreserveUntouchedSettingsAndCannotChangeBankContents() throws {
    var spec = DocumentTemplateSpec.standard
    spec.logoAssetId = "owner-uploaded-logo"
    let changes = try JSONDecoder().decode(
      VoiceTemplateChanges.self,
      from: Data(
        (#"{"layout":null,"accent":null,"logoPosition":"right","logoWidth":null,"bankPosition":"footer","#
          + #""photoLayout":null,"footer":null,"wantsLogoUpload":false}"#).utf8))
    XCTAssertTrue(changes.valid)
    changes.apply(to: &spec)
    XCTAssertEqual(spec.logoAssetId, "owner-uploaded-logo")
    XCTAssertEqual(spec.logoPosition, "right")
    XCTAssertEqual(spec.bankPosition, "footer")
    XCTAssertEqual(spec.layout, "classic")
  }
  func testCapturedDocumentAPICannotSendAfterBusinessSwitch() async throws {
    let url = try XCTUnwrap(URL(string: "https://\(UUID().uuidString).example.test"))
    defer { try? SessionKeychain.save(nil, account: url.absoluteString) }
    try SessionKeychain.save("fixture", account: url.absoluteString)
    var sentDocument = false
    let session = AuthSession(
      serviceURL: url,
      transport: { request in
        let location = try XCTUnwrap(request.url)
        let json: String
        switch location.path {
        case "/auth/session": json = #"{"user":{"id":"owner","email":"owner@example.test"}}"#
        case "/api/businesses": json = #"[{"id":"a","name":"A","role":"owner"}]"#
        default:
          sentDocument = true
          json = "{}"
        }
        return (
          Data(json.utf8),
          try XCTUnwrap(
            HTTPURLResponse(
              url: location, statusCode: 200, httpVersion: nil, headerFields: nil))
        )
      })
    await session.restore()
    let captured = session.documentAPI()
    session.businessID = "b"
    do {
      _ = try await captured.raw("api/documents", "GET", nil, "application/json", [])
      XCTFail("Old business request was sent")
    } catch is CancellationError {}
    XCTAssertFalse(sentDocument)
  }
  func testCommercialReviewDeduplicatesCallsRejectsBusyAndClosesWithoutSaving() throws {
    let transport = VoiceFixtureTransport()
    var api = VoiceAPI { _, _, _ in Data() }
    api.documents = DocumentAPI { _, _, _, _, _ in Data() }
    let coordinator = VoiceCommercialCoordinator(api: api, transport: transport)
    let incomplete = VoiceCommercialCall(id: "missing", document: .init(
      kind: "estimate", workDescription: "Work", notes: "",
      lines: [.init(description: "Work", quantity: nil, unitPrice: nil)]))
    coordinator.receive(incomplete, busy: false)
    coordinator.receive(incomplete, busy: false)
    XCTAssertNil(coordinator.pending)
    XCTAssertEqual(transport.results.map(\.status), ["draft_not_saved_ask_for_net_unit_price_for_line_1"])

    let details = VoiceDocumentDetails(kind: "estimate", workDescription: "Work", notes: "",
      lines: [.init(description: "Work", quantity: "1", unitPrice: "400")])
    let first = VoiceCommercialCall(id: "first", document: details)
    coordinator.receive(first, busy: false)
    coordinator.receive(first, busy: false)
    XCTAssertEqual(coordinator.pending?.id, "first")
    XCTAssertEqual(transport.resultIDs, ["missing"])
    coordinator.receive(VoiceCommercialCall(id: "second", document: details), busy: false)
    XCTAssertEqual(transport.results.last?.status, "busy_reviewing_details")
    coordinator.close()
    coordinator.finish(status: "saved")
    XCTAssertNil(coordinator.pending)
    XCTAssertFalse(transport.results.contains { $0.status == "saved" })
  }
  func testPhotoNormalizationIsBoundedAndVATEntryDoesNotTruncatePrecision() throws {
    let image = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1000)).image { context in
      UIColor.systemGreen.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
    }
    let data = try DocumentImage.jpeg(image)
    XCTAssertLessThanOrEqual(data.count, 140_000)
    let normalized = try XCTUnwrap(UIImage(data: data))
    XCTAssertLessThanOrEqual(normalized.size.width, 1280)
    XCTAssertEqual(try DocumentDisplay.taxRate("13.50"), 1350)
    XCTAssertThrowsError(try DocumentDisplay.taxRate("13.555"))
    XCTAssertThrowsError(try DocumentDisplay.taxRate("1e2"))
  }
  func testCurrentDocumentUnauthorizedReturnsToSignIn() async throws {
    let url = try XCTUnwrap(URL(string: "https://\(UUID().uuidString).example.test"))
    defer { try? SessionKeychain.save(nil, account: url.absoluteString) }
    try SessionKeychain.save("fixture", account: url.absoluteString)
    let session = AuthSession(
      serviceURL: url,
      transport: { request in
        let location = try XCTUnwrap(request.url)
        let json: String
        let status: Int
        switch location.path {
        case "/auth/session":
          json = #"{"user":{"id":"owner","email":"owner@example.test"}}"#
          status = 200
        case "/api/businesses":
          json = #"[{"id":"a","name":"A","role":"owner"}]"#
          status = 200
        default:
          json = #"{"error":"Session expired"}"#
          status = 401
        }
        return (
          Data(json.utf8),
          try XCTUnwrap(
            HTTPURLResponse(
              url: location, statusCode: status, httpVersion: nil, headerFields: nil))
        )
      })
    await session.restore()
    do {
      _ = try await session.documentAPI().raw("api/documents", "GET", nil, "application/json", [])
      XCTFail("Expired document session was accepted")
    } catch SessionError.expired {}
    XCTAssertNil(session.user)
    XCTAssertNil(session.businessID)
    XCTAssertNil(SessionKeychain.read(account: url.absoluteString))
  }
  func testLateDocumentListCannotReplaceRelinkedCustomer() async throws {
    var resume: CheckedContinuation<Data, Error>?
    let older = try documentListData("old")
    let newer = try documentListData("new")
    let api = DocumentAPI { path, _, _, _, query in
      if path == "api/documents" {
        if query.first(where: { $0.name == "customerId" })?.value == "old" {
          return try await withCheckedThrowingContinuation { resume = $0 }
        }
        return newer
      }
      return try self.fixture(
        path == "api/document-profile" ? "document-profile" : "document-templates")
    }
    let workspace = DocumentWorkspace(api: api, owner: true)
    let old = Job(
      id: "job", title: "Work", customer: "Old customer", site: "", status: "enquiry",
      customerID: "old", contextVersion: 1, version: 1)
    let replacement = Job(
      id: "job", title: "Work", customer: "New customer", site: "", status: "enquiry",
      customerID: "new", contextVersion: 2, version: 2)
    let loading = Task { await workspace.load(job: old) }
    for _ in 0..<100 {
      if resume != nil { break }
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTAssertNotNil(resume)
    await workspace.load(job: replacement)
    resume?.resume(returning: older)
    await loading.value
    XCTAssertEqual(workspace.documents.first?.id, "new")
    XCTAssertEqual(workspace.selection.customerId, "new")
    XCTAssertEqual(workspace.selection.contextVersion, 2)
    XCTAssertFalse(workspace.busy)
  }
  func fixture(_ name: String, ext: String = "json") throws -> Data {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext))
    return try Data(contentsOf: url)
  }
  func documentJob() -> Job {
    Job(
      id: "job", title: "Front garden", customer: "Sample customer", site: "Dublin 6",
      status: "enquiry", customerID: "customer", contextVersion: 1, version: 1)
  }
}

@MainActor extension CommercialDocumentTests {
  func testBusinessDetailsValidateAndSeedNewDraftsWithoutChangingExistingTerms() throws {
    let record = try JSONDecoder().decode(
      CommercialDocument.self, from: fixture("commercial-document"))
    var profile = record.snapshot.seller
    XCTAssertNil(profile.displayEmail)
    XCTAssertNil(profile.terms)
    profile.displayEmail = " office@example.test "
    profile.phone = "+353 1 555 0100"
    profile.terms = "Payment within 14 days."
    let prepared = try profile.preparedForSave(rate: "13.50")
    XCTAssertEqual(prepared.displayEmail, "office@example.test")
    XCTAssertEqual(prepared.defaultTaxBps, 1350)
    let decoded = try JSONDecoder().decode(
      DocumentProfile.self, from: JSONEncoder().encode(prepared))
    XCTAssertEqual(decoded.phone, prepared.phone)
    XCTAssertEqual(decoded.terms, prepared.terms)
    let draft = DocumentWrite(context: record.snapshot.context, profile: prepared)
    XCTAssertEqual(draft.notes, prepared.terms)
    let voice = DocumentWrite(
      context: record.snapshot.context, profile: prepared, notes: "Site visit first.")
    XCTAssertEqual(voice.notes, "Site visit first.\n\nPayment within 14 days.")
    let same = DocumentWrite(
      context: record.snapshot.context, profile: prepared, notes: draft.notes)
    XCTAssertEqual(same.notes, draft.notes)
    let edit = DocumentWrite(document: record, profile: prepared, context: record.snapshot.context)
    XCTAssertEqual(edit.notes, record.snapshot.notes)
    profile.displayEmail = "invalid email"
    XCTAssertThrowsError(try profile.preparedForSave(rate: "13.50"))
    profile.displayEmail = ""
    profile.vatStatus = "not_registered"
    XCTAssertEqual(try profile.preparedForSave(rate: "not a rate").defaultTaxBps, 0)
    profile.legalName = "  "
    XCTAssertThrowsError(try profile.preparedForSave(rate: "0"))
  }
}
