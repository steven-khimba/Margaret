import XCTest

@testable import Margaret

@MainActor final class DraftSaveTests: XCTestCase {
  @MainActor private final class Backend {
    var keys: [String] = []
    var bodies: [Data] = []
    var records: [String: Data] = [:]
    var learningSources = 0
    var loseReply = true
    var reject = false
    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
      let key = try XCTUnwrap(request.value(forHTTPHeaderField: "Idempotency-Key"))
      let body = try XCTUnwrap(request.httpBody)
      let url = try XCTUnwrap(request.url)
      keys.append(key)
      bodies.append(body)
      if reject { return try response(url, data: Data("{}".utf8), status: 400) }
      if let original = records[key] {
        XCTAssertEqual(body, original, "A retry must resend the complete original payload")
      } else {
        records[key] = body
        if url.path.hasSuffix("/notes") {
          let input = try JSONDecoder().decode(NoteSubmission.self, from: body)
          if !input.excludeLearning { learningSources += 1 }
        }
      }
      if loseReply {
        loseReply = false
        throw URLError(.networkConnectionLost)
      }
      let data: Data
      if url.path.hasSuffix("/notes") {
        let input = try JSONDecoder().decode(NoteSubmission.self, from: body)
        data = try JSONEncoder().encode(SiteNote(id: key, body: input.text))
      } else {
        data = try JSONEncoder().encode(
          Job(
            id: key, title: "Work", customer: "Customer", site: "",
            status: "enquiry", customerID: "customer", contextVersion: 1))
      }
      return try response(url, data: data, status: 201)
    }
    private func response(_ url: URL, data: Data, status: Int) throws -> (Data, URLResponse) {
      (
        data,
        try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
      )
    }
  }
  private func session(_ url: URL, _ backend: Backend) -> AuthSession {
    let session = AuthSession(serviceURL: url, transport: backend.send)
    session.user = AuthUser(id: "owner", email: "owner@example.test")
    session.businessID = "business"
    return session
  }
  private func url() throws -> URL {
    try XCTUnwrap(URL(string: "https://draft-save-\(UUID().uuidString).example.test"))
  }
  private func job() -> Job {
    Job(
      id: "job", title: "Work", customer: "Customer", site: "", status: "enquiry",
      customerID: "customer", contextVersion: 1)
  }

  func testExcludedNoteRetriesOriginalRequestAfterRestartThenAllowsAnIntentionalNewSave()
    async throws {
    let endpoint = try url()
    let backend = Backend()
    let selected = job()
    let first = MargaretStore(session: session(endpoint, backend))
    first.jobs = [selected]
    first.memory.updateNote(job: selected, text: "Private draft")
    first.memory.setNoteExclusion(jobID: selected.id, excluded: true)
    do {
      _ = try await first.saveNote(jobID: selected.id, text: "Private draft")
      XCTFail("Expected a lost committed reply")
    } catch is URLError {}
    let restored = MargaretStore(session: session(endpoint, backend))
    restored.jobs = [selected]
    XCTAssertTrue(restored.memory.noteExclusion(jobID: selected.id))
    _ = try await restored.saveNote(jobID: selected.id, text: "Private draft")
    XCTAssertEqual(backend.keys[0], backend.keys[1])
    XCTAssertEqual(backend.records.count, 1)
    XCTAssertEqual(backend.learningSources, 0)
    let completed = MargaretStore(session: session(endpoint, backend))
    XCTAssertNil(completed.memory.notes[selected.id])
    XCTAssertNil(completed.memory.pendingNote(jobID: selected.id))
    completed.jobs = [selected]
    completed.memory.updateNote(job: selected, text: "Private draft")
    _ = try await completed.saveNote(jobID: selected.id, text: "Private draft")
    XCTAssertNotEqual(backend.keys[1], backend.keys[2])
    XCTAssertEqual(backend.records.count, 2)
    XCTAssertEqual(backend.learningSources, 1)
  }

  func testEnquiryRetriesFrozenDetailsDespiteCustomerRefreshAndPreservesNewerWriting() async throws {
    let endpoint = try url()
    let backend = Backend()
    let first = MargaretStore(session: session(endpoint, backend))
    first.memory.enquiry = EnquiryDraft(
      customer: "Old label", title: "Work", site: "", customerId: "customer")
    do {
      _ = try await first.createEnquiry(
        customer: "Old label", title: "Work", site: "", customerId: "customer")
      XCTFail("Expected a lost committed reply")
    } catch is URLError {}
    let restored = MargaretStore(session: session(endpoint, backend))
    restored.memory.enquiry.customer = "Renamed"
    let draft = restored.memory.enquiry
    _ = try await restored.createEnquiry(
      customer: draft.customer, title: draft.title, site: draft.site,
      customerId: draft.customerId)
    XCTAssertEqual(backend.keys[0], backend.keys[1])
    XCTAssertEqual(backend.bodies[0], backend.bodies[1])
    XCTAssertEqual(backend.records.count, 1)
    XCTAssertEqual(restored.memory.enquiry.customer, "Renamed")
    XCTAssertNil(restored.memory.pendingEnquiry)
    let reloaded = MargaretStore(session: session(endpoint, backend))
    XCTAssertEqual(reloaded.memory.enquiry.customer, "Renamed")
    XCTAssertNil(reloaded.memory.pendingEnquiry)
  }

  func testValidationRejectionUnlocksTheDraftAndEditedInputStartsANewOperation() async throws {
    let endpoint = try url()
    let backend = Backend()
    backend.reject = true
    backend.loseReply = false
    let store = MargaretStore(session: session(endpoint, backend))
    store.memory.enquiry = EnquiryDraft(customer: "Customer", title: "Invalid", site: "")
    do {
      _ = try await store.createEnquiry(customer: "Customer", title: "Invalid", site: "")
      XCTFail("Expected validation rejection")
    } catch is SaveRequestRejection {}
    XCTAssertNil(store.memory.pendingEnquiry)
    backend.reject = false
    store.memory.enquiry.title = "Corrected"
    _ = try await store.createEnquiry(customer: "Customer", title: "Corrected", site: "")
    XCTAssertNotEqual(backend.keys[0], backend.keys[1])
    XCTAssertEqual(backend.records.count, 1)
    XCTAssertTrue(store.memory.enquiry.isEmpty)
  }

  func testExistingLegacyKeyAndExcludedPayloadAreAdoptedBeforeRetry() async throws {
    let endpoint = try url()
    let backend = Backend()
    let selected = job()
    let original = session(endpoint, backend)
    let oldStore = MargaretStore(session: original)
    oldStore.memory.updateNote(job: selected, text: "Private draft")
    let input = NoteSubmission(
      text: "Private draft", excludeLearning: true,
      customerId: "customer", contextVersion: 1)
    do {
      let _: SiteNote = try await original.request(
        "api/jobs/job/notes", method: "POST", body: input)
      XCTFail("Expected a lost legacy reply")
    } catch is URLError {}
    let upgraded = MargaretStore(session: session(endpoint, backend))
    upgraded.jobs = [selected]
    try upgraded.restorePendingNote(jobID: selected.id)
    XCTAssertTrue(upgraded.memory.noteExclusion(jobID: selected.id))
    _ = try await upgraded.saveNote(jobID: selected.id, text: "Private draft")
    XCTAssertEqual(backend.keys[0], backend.keys[1])
    XCTAssertEqual(backend.records.count, 1)
    XCTAssertEqual(backend.learningSources, 0)
    XCTAssertNil(try upgraded.session.existingSaveKey(path: "api/jobs/job/notes", body: input))
  }

  func testConfirmingOldNotePreservesLaterTextAndPrivacyEdits() async throws {
    let endpoint = try url()
    let backend = Backend()
    let selected = job()
    let store = MargaretStore(session: session(endpoint, backend))
    store.jobs = [selected]
    store.memory.updateNote(job: selected, text: "Private draft")
    do {
      _ = try await store.saveNote(jobID: selected.id, text: "Private draft", excludeLearning: true)
      XCTFail("Expected a lost reply")
    } catch is URLError {}
    store.memory.updateNote(job: selected, text: "Later writing")
    store.memory.setNoteExclusion(jobID: selected.id, excluded: false)
    _ = try await store.saveNote(jobID: selected.id, text: "Later writing")
    XCTAssertEqual(backend.records.count, 1)
    XCTAssertEqual(backend.learningSources, 0)
    XCTAssertEqual(store.memory.notes[selected.id], "Later writing")
    _ = try await store.saveNote(jobID: selected.id, text: "Later writing")
    XCTAssertEqual(backend.records.count, 2)
    XCTAssertEqual(backend.learningSources, 1)
  }

  func testLegacyEnquiryIsRecoveredBeforeItsCustomerNameRefreshes() async throws {
    let endpoint = try url()
    let backend = Backend()
    let original = session(endpoint, backend)
    let store = MargaretStore(session: original)
    let draft = EnquiryDraft(customer: "Old label", title: "Work", site: "", customerId: "customer")
    store.memory.enquiry = draft
    do {
      let _: Job = try await original.request(
        "api/jobs", method: "POST", body: EnquirySubmission(draft))
      XCTFail("Expected a lost legacy reply")
    } catch is URLError {}
    let upgraded = MargaretStore(session: session(endpoint, backend))
    try upgraded.restorePendingEnquiry()
    XCTAssertEqual(upgraded.memory.pendingEnquiry?.draft.customer, "Old label")
    _ = try await upgraded.createEnquiry(
      customer: "Renamed", title: "Work", site: "", customerId: "customer")
    XCTAssertEqual(backend.keys[0], backend.keys[1])
    XCTAssertEqual(backend.records.count, 1)
    XCTAssertTrue(upgraded.memory.enquiry.isEmpty)
  }

  func testExplicitRetryAfterClearUndoCompletesTheRestoredDraft() async throws {
    let endpoint = try url()
    let backend = Backend()
    let selected = job()
    let store = MargaretStore(session: session(endpoint, backend))
    store.jobs = [selected]
    store.memory.updateNote(job: selected, text: "Private draft")
    do {
      _ = try await store.saveNote(jobID: selected.id, text: "Private draft", excludeLearning: true)
      XCTFail("Expected a lost reply")
    } catch is URLError {}
    let undo = SavedNoteDraft(
      text: "Private draft", context: store.memory.noteContext(jobID: selected.id),
      excludeLearning: true)
    store.memory.notes[selected.id] = nil
    store.memory.restoreNote(jobID: selected.id, draft: undo)
    _ = try await store.saveNote(jobID: selected.id, text: "Private draft")
    XCTAssertNil(store.memory.notes[selected.id])
    XCTAssertNil(store.memory.pendingNote(jobID: selected.id))
    XCTAssertEqual(backend.records.count, 1)
    XCTAssertEqual(backend.learningSources, 0)
  }
}
