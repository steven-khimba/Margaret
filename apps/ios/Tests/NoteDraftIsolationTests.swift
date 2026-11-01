import XCTest

@testable import Margaret

@MainActor final class NoteDraftIsolationTests: XCTestCase {
  private func job(customer: String = "a", version: Int = 1) -> Job {
    Job(
      id: "job", title: "Work", customer: customer, site: "", status: "enquiry",
      customerID: customer, contextVersion: version)
  }
  private func file() -> URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(
      path: "draft.json")
  }
  func testDraftKeepsOriginalCustomerAcrossRefreshRestartAndUndo() throws {
    let url = file()
    let memory = WorkspaceMemory(fileURL: url)
    memory.updateNote(job: job(), text: "Customer A private writing")
    memory.updateNote(job: job(customer: "b", version: 2), text: "Customer A edited writing")
    let restored = WorkspaceMemory(fileURL: url)
    XCTAssertEqual(
      restored.noteContext(jobID: "job"), NoteDraftContext(customerId: "a", contextVersion: 1))
    let undo = SavedNoteDraft(
      text: try XCTUnwrap(restored.notes["job"]), context: restored.noteContext(jobID: "job"))
    restored.notes["job"] = nil
    restored.restoreNote(jobID: "job", draft: undo)
    XCTAssertEqual(restored.noteContext(jobID: "job"), undo.context)
    restored.notes["job"] = nil
    restored.updateNote(job: job(customer: "b", version: 2), text: "New B writing")
    XCTAssertEqual(
      restored.noteContext(jobID: "job"), NoteDraftContext(customerId: "b", contextVersion: 2))
  }
  func testLegacyDraftIsPreservedWithoutSilentlyAssigningACustomer() throws {
    let url = file()
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let legacy =
      "{\"version\":1,\"enquiry\":{\"customer\":\"\",\"title\":\"\",\"site\":\"\"},"
      + "\"notes\":{\"job\":\"Legacy private writing\"}}"
    try Data(legacy.utf8).write(to: url)
    let memory = WorkspaceMemory(fileURL: url)
    memory.updateNote(job: job(customer: "b", version: 2), text: "Legacy private writing edited")
    XCTAssertNil(memory.noteContext(jobID: "job"))
    XCTAssertEqual(WorkspaceMemory(fileURL: url).notes["job"], "Legacy private writing edited")
    XCTAssertNil(WorkspaceMemory(fileURL: url).noteContext(jobID: "job"))
  }
  func testSaveRejectsRelinkedOrUnboundDraftAndDoesNotLeaveTheButtonBusy() async throws {
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { _ in
        XCTFail("A stale draft must not reach the network")
        throw URLError(.badURL)
      })
    let store = MargaretStore(session: session)
    store.memory.updateNote(job: job(), text: "A private writing")
    store.jobs = [job(customer: "b", version: 2)]
    do {
      _ = try await store.saveNote(jobID: "job", text: "A private writing")
      XCTFail("Relinked draft was accepted")
    } catch NoteDraftError.customerChanged {}
    XCTAssertTrue(store.savingNoteIDs.isEmpty)
    store.memory.notes["job"] = nil
    store.memory.notes["job"] = "Unbound writing"
    do {
      _ = try await store.saveNote(jobID: "job", text: "Unbound writing")
      XCTFail("Unbound draft was accepted")
    } catch NoteDraftError.unbound {}
    XCTAssertTrue(store.savingNoteIDs.isEmpty)
  }
  func testJobSelectionCarriesCustomerAndGenerationInBodyAndQuery() throws {
    let selected = LearningSelection.job(job())
    struct Binding: Decodable {
      let customerId: String
      let contextVersion: Int
    }
    let encoded = try JSONDecoder().decode(Binding.self, from: JSONEncoder().encode(selected))
    XCTAssertEqual(encoded.customerId, "a")
    XCTAssertEqual(encoded.contextVersion, 1)
    XCTAssertEqual(selected.query.first { $0.name == "customerId" }?.value, "a")
    XCTAssertEqual(selected.query.first { $0.name == "contextVersion" }?.value, "1")
  }
  func testNoteReadsBindTheSelectionAndRejectAResponseForAnotherCustomer() async throws {
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        let url = try XCTUnwrap(request.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.first { $0.name == "customerId" }?.value, "a")
        XCTAssertEqual(items?.first { $0.name == "contextVersion" }?.value, "1")
        let response = try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        return (
          Data(
            "{\"customer_id\":\"b\",\"context_version\":2,\"notes\":[{\"id\":\"private\",\"body\":\"B only\"}]}"
              .utf8), response
        )
      })
    let store = MargaretStore(session: session)
    do {
      _ = try await store.notes(job: job())
      XCTFail("Another customer's notes were accepted")
    } catch PilotError.jobUnavailable {}
  }
}
