import XCTest

@testable import Margaret

@MainActor final class VoiceNoteTests: XCTestCase {
  let job = Job(
    id: "job", title: "Patio repair", customer: "Niamh Byrne", site: "Dublin",
    status: "enquiry", customerID: "customer", contextVersion: 1)
  let original = VoiceNoteRecord(
    id: "note", body: "Side gate is 90 cm wide.", version: 3, status: "active")

  func testOnlyCompletedValidToolsReachReviewAndNeverSaveWithoutConfirmation() async throws {
    let item = VoiceWireItem(
      type: "function_call", callID: "call", name: "prepare_note",
      arguments: "{\"action\":\"add\",\"noteId\":null,\"text\":\"Bring the wheelbarrow.\"}")
    XCTAssertNil(
      VoiceWireEvent(
        type: "response.event",
        event: .init(type: "response.function_call_arguments.done", item: item)
      ).noteCall)
    let proposal = try XCTUnwrap(
      VoiceWireEvent(
        type: "response.event", event: .init(type: "response.output_item.done", item: item)
      ).noteCall)
    var saves = 0
    let transport = VoiceFixtureTransport()
    let notes = VoiceNoteCoordinator(
      api: fixture { _ in
        saves += 1
        throw VoiceError.connection
      }, transport: transport)
    notes.receive(proposal, busy: false)
    notes.receive(proposal, busy: false)
    await notes.load()
    XCTAssertFalse(notes.canSave, "An unpinned call requires explicit job selection")
    await notes.choose(job)
    XCTAssertTrue(notes.canSave)
    XCTAssertEqual(saves, 0)
    notes.cancel()
    XCTAssertEqual(transport.results.last?.status, "cancelled")
    notes.receive(proposal, busy: false)
    XCTAssertNil(notes.pending)
  }

  func testUpdateUsesFreshOriginalVersionAndRetryFreezesExactPayload() async throws {
    var submissions: [VoiceNoteSubmission] = []
    let api = fixture { submission in
      submissions.append(submission)
      if submissions.count == 1 { throw VoiceError.connection }
      return Data(
        "{\"id\":\"note\",\"body\":\"Gate is 95 cm wide.\",\"version\":4,\"status\":\"active\"}"
          .utf8)
    }
    let transport = VoiceFixtureTransport()
    let notes = VoiceNoteCoordinator(api: api, transport: transport)
    notes.receive(call("update", noteID: "note", text: "Gate is 95 cm wide."), busy: false)
    await notes.load()
    await notes.choose(job)
    XCTAssertEqual(notes.selectedNote?.version, 3)
    await notes.save()
    XCTAssertNotNil(notes.pending)
    XCTAssertNotNil(notes.error)
    XCTAssertTrue(transport.results.isEmpty)
    notes.text = "Changed after attempted save"
    await notes.save()
    XCTAssertEqual(submissions.count, 2)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    XCTAssertEqual(try encoder.encode(submissions[0]), try encoder.encode(submissions[1]))
    XCTAssertEqual(submissions[0].change.customerId, "customer")
    XCTAssertEqual(submissions[0].change.version, 3)
    XCTAssertEqual(submissions[0].change.text, "Gate is 95 cm wide.")
    XCTAssertNil(notes.pending)
    XCTAssertEqual(transport.results.last?.status, "saved")
    XCTAssertEqual(transport.results.last?.noteID, "note")
    XCTAssertEqual(transport.results.last?.note?.version, 4)
  }

  func testArchiveRequiresSelectionAndPreservesUnknownOutcome() async throws {
    var attempts = 0
    let notes = VoiceNoteCoordinator(
      api: fixture { input in
        attempts += 1
        XCTAssertNil(input.change.text)
        XCTAssertNil(input.change.excludeLearning)
        XCTAssertEqual(input.change.action, "archive")
        throw VoiceError.connection
      }, transport: VoiceFixtureTransport())
    notes.receive(call("archive"), busy: false)
    await notes.load()
    await notes.choose(job)
    XCTAssertFalse(notes.canSave)
    notes.selectNote(original)
    await notes.save()
    XCTAssertEqual(attempts, 1)
    let output = VoiceFixtureTransport()
    let second = VoiceNoteCoordinator(
      api: fixture { _ in throw VoiceError.connection }, transport: output)
    second.receive(call("archive", noteID: "note"), busy: false)
    await second.load()
    await second.choose(job)
    await second.save()
    second.cancel()
    XCTAssertEqual(output.results.last?.status, "save_outcome_unknown_check_notes")
  }

  func testInvalidBusyAndCrossCustomerSelectionsCannotMutate() async throws {
    let transport = VoiceFixtureTransport()
    var api = fixture { _ in
      XCTFail("Must not save")
      throw VoiceError.connection
    }
    api.context = LearningSelection(
      customerId: "different-customer", jobId: "job", contextVersion: 1)
    let notes = VoiceNoteCoordinator(api: api, transport: transport)
    notes.receive(VoiceNoteCall(id: "invalid", details: nil), busy: false)
    XCTAssertEqual(transport.results.last?.status, "invalid_note_details_nothing_saved")
    notes.receive(call("add", id: "busy", text: "New note"), busy: true)
    XCTAssertEqual(transport.results.last?.status, "busy_reviewing_details")
    notes.receive(call("add", text: "New note"), busy: false)
    await notes.load()
    XCTAssertNil(notes.selectedJob)
    XCTAssertFalse(notes.canSave)
    XCTAssertNotNil(notes.error)
    notes.close()
    await notes.save()
    XCTAssertNil(notes.pending)
    XCTAssertFalse(VoiceNoteDetails(action: "add", noteId: "note", text: "Text").valid)
    XCTAssertFalse(VoiceNoteDetails(action: "archive", noteId: nil, text: "Replacement").valid)
  }

  func testCallRoutesNotesAndBlocksCompetingReviews() async throws {
    let transport = VoiceFixtureTransport()
    let session = VoiceSession(
      api: fixture { _ in throw VoiceError.connection }, transport: transport,
      tone: VoiceFixtureTone())
    transport.onEvent?(.note(call("add", text: "Bring the wheelbarrow.")))
    XCTAssertNotNil(session.notes.pending)
    transport.onEvent?(
      .job(
        VoiceJobProposal(
          id: "job-call",
          details: VoiceJobDetails(customer: "Niamh", title: "Patio", site: "", trade: "painting")))
    )
    XCTAssertNil(session.pendingJob)
    XCTAssertEqual(transport.results.last?.status, "busy_reviewing_details")
    session.hangUp()
    XCTAssertNil(session.notes.pending)
  }

  func call(_ action: String, id: String = "call", noteID: String? = nil, text: String = "")
    -> VoiceNoteCall {
    VoiceNoteCall(id: id, details: VoiceNoteDetails(action: action, noteId: noteID, text: text))
  }
  func fixture(save: @escaping (VoiceNoteSubmission) throws -> Data) -> VoiceAPI {
    VoiceAPI { path, _, body in
      if path == "api/bootstrap" {
        return try JSONEncoder().encode(JobEnvelope(jobs: [self.job]))
      }
      if path.hasPrefix("api/jobs/") {
        return try JSONEncoder().encode(
          VoiceNoteFixtureDetail(customerId: "customer", contextVersion: 1, notes: [self.original]))
      }
      return try save(try XCTUnwrap(body as? VoiceNoteSubmission))
    }
  }
  private struct JobEnvelope: Encodable { let jobs: [Job] }
}

private struct VoiceNoteFixtureDetail: Encodable {
  let customerId: String
  let contextVersion: Int
  let notes: [VoiceNoteRecord]
  enum CodingKeys: String, CodingKey {
    case notes
    case customerId = "customer_id"
    case contextVersion = "context_version"
  }
}
