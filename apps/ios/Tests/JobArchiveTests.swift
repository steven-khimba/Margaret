import XCTest

@testable import Margaret

@MainActor final class JobArchiveTests: XCTestCase {
  private func job() -> Job {
    Job(
      id: "archive-job", title: "Patio repair", customer: "Niamh Byrne", site: "Dublin",
      status: "in_progress", customerID: "customer-a", contextVersion: 1, version: 4)
  }
  func testArchiveRetryKeepsExactPayloadAndRestorationKeepsTheWorkStage() async throws {
    let original = job()
    var attempts: [JobArchiveSubmission] = []
    let model = JobArchiveModel(
      api: DocumentAPI { path, method, data, _, _ in
        XCTAssertEqual(path, "api/jobs/archive-job/archive")
        XCTAssertEqual(method, "POST")
        let input = try JSONDecoder().decode(JobArchiveSubmission.self, from: XCTUnwrap(data))
        attempts.append(input)
        if attempts.count == 1 { throw URLError(.networkConnectionLost) }
        var saved = original
        saved.version = input.version + 1
        saved.archivedAt = input.archived ? "2026-11-03T10:00:00.000Z" : nil
        return try JSONEncoder().encode(saved)
      })
    let failed = await model.save(job: original)
    XCTAssertNil(failed)
    XCTAssertNotNil(model.error)
    var changed = original
    changed.version = 99
    let savedResult = await model.save(job: changed)
    let saved = try XCTUnwrap(savedResult)
    XCTAssertEqual(attempts[0], attempts[1])
    XCTAssertEqual(saved.status, original.status)
    XCTAssertTrue(saved.isArchived)
    let restoredResult = await model.save(job: saved)
    let restored = try XCTUnwrap(restoredResult)
    XCTAssertFalse(restored.isArchived)
    XCTAssertEqual(restored.status, original.status)
    XCTAssertEqual(attempts[2].version, 5)
    XCTAssertNotEqual(attempts[1].operation, attempts[2].operation)
  }
  func testArchivePreservesDraftsAndLateResponsesCannotReplaceANewerJob() throws {
    let original = job()
    let store = MargaretStore(session: AuthSession())
    store.jobs = [original]
    store.memory.lastJobID = original.id
    store.memory.updateNote(job: original, text: "Bring the narrow wheelbarrow.")
    defer { store.memory.notes[original.id] = nil }
    var archived = original
    archived.archivedAt = "2026-11-03T10:00:00.000Z"
    archived.version = 5
    store.applyArchiveChange(archived)
    XCTAssertTrue(store.jobs.isEmpty)
    XCTAssertNil(store.recentJob)
    XCTAssertEqual(store.archivedJobs.map(\.id), [original.id])
    XCTAssertEqual(store.memory.notes[original.id], "Bring the narrow wheelbarrow.")
    var restored = original
    restored.version = 6
    store.applyArchiveChange(restored)
    store.applyArchiveChange(archived)
    XCTAssertEqual(store.jobs.first?.version, 6)
    XCTAssertTrue(store.archivedJobs.isEmpty)
    var relinked = restored
    relinked.customerID = "new-customer"
    relinked.contextVersion = 2
    relinked.version = 7
    store.jobs = [relinked]
    archived.version = 8
    store.applyArchiveChange(archived)
    XCTAssertEqual(store.jobs.first?.customerID, "new-customer")
  }
  func testDefinitiveConflictBlocksBlindRetryAndInvalidReplyNeverClaimsSuccess() async throws {
    var attempts = 0
    let conflict = JobArchiveModel(
      api: DocumentAPI { _, _, _, _, _ in
        attempts += 1
        throw DocumentServiceFailure(status: 409, message: "Job changed")
      })
    let first = await conflict.save(job: job())
    let second = await conflict.save(job: job())
    XCTAssertNil(first)
    XCTAssertNil(second)
    XCTAssertEqual(attempts, 1)
    XCTAssertTrue(conflict.blocked)
    XCTAssertFalse(conflict.busy)
    let original = job()
    let invalid = JobArchiveModel(
      api: DocumentAPI { _, _, _, _, _ in
        var saved = original
        saved.customerID = "another-customer"
        saved.archivedAt = "2026-11-03T10:00:00Z"
        saved.version = 5
        return try JSONEncoder().encode(saved)
      })
    let result = await invalid.save(job: original)
    XCTAssertNil(result)
    XCTAssertNotNil(invalid.pending)
    XCTAssertNotNil(invalid.error)
  }
  func testHistoricalJobsDecodeWithoutAnArchiveAndListsRejectUnarchivedRows() async throws {
    let old = Data(
      #"{"id":"job","title":"Patio","customer":"Niamh","site":"","status":"completed"}"#.utf8)
    XCTAssertFalse(try JSONDecoder().decode(Job.self, from: old).isArchived)
    let original = job()
    let model = ArchivedJobsModel(
      api: DocumentAPI { path, _, _, _, query in
        XCTAssertEqual(path, "api/jobs")
        XCTAssertEqual(query, [URLQueryItem(name: "archived", value: "true")])
        return try JSONEncoder().encode([original])
      })
    let store = MargaretStore(session: AuthSession())
    await model.load(into: store)
    XCTAssertNotNil(model.error)
    XCTAssertTrue(store.archivedJobs.isEmpty)
  }
  func testLateActiveRefreshCannotResurrectAnArchivedJob() async throws {
    let original = job()
    var reply: CheckedContinuation<(Data, URLResponse), Never>?
    let url = try XCTUnwrap(URL(string: "https://fixture.example.test/api/bootstrap"))
    let session = AuthSession(serviceURL: url, transport: { _ in
      await withCheckedContinuation { reply = $0 }
    })
    let store = MargaretStore(session: session)
    store.jobs = [original]
    let loading = Task { await store.refresh() }
    for _ in 0..<50 where reply == nil { await Task.yield() }
    var archived = original
    archived.version = 5
    archived.archivedAt = "2026-11-03T10:00:00.000Z"
    store.applyArchiveChange(archived)
    struct Workspace: Encodable { let jobs: [Job] }
    try XCTUnwrap(reply).resume(returning: (
      try JSONEncoder().encode(Workspace(jobs: [original])),
      try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))))
    await loading.value
    XCTAssertTrue(store.jobs.isEmpty)
    XCTAssertEqual(store.archivedJobs.first?.version, 5)
  }
  func testLateArchivedListCannotReplaceARestoredJob() async throws {
    let original = job()
    let store = MargaretStore(session: AuthSession())
    var archived = original
    archived.version = 5
    archived.archivedAt = "2026-11-03T10:00:00.000Z"
    store.applyArchiveChange(archived)
    var reply: CheckedContinuation<Data, Never>?
    let model = ArchivedJobsModel(api: DocumentAPI { _, _, _, _, _ in
      await withCheckedContinuation { reply = $0 }
    })
    let loading = Task { await model.load(into: store) }
    for _ in 0..<50 where reply == nil { await Task.yield() }
    var restored = original
    restored.version = 6
    store.applyArchiveChange(restored)
    try XCTUnwrap(reply).resume(returning: try JSONEncoder().encode([archived]))
    await loading.value
    XCTAssertTrue(store.archivedJobs.isEmpty)
    XCTAssertEqual(store.jobs.first?.version, 6)
  }
}
