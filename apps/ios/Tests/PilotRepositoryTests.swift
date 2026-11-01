import XCTest

@testable import Margaret

final class PilotRepositoryTests: XCTestCase {
  private func location() -> URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(
      path: "pilot.json")
  }
  func testEnquiryAndNotesSurviveRepositoryRestart() async throws {
    let url = location()
    let repository = PilotRepository(fileURL: url)
    try await repository.createEnquiry(
      customer: "  Test customer  ", title: " Paint hall ", site: "Dublin")
    let snapshot = try await repository.load()
    let job = try XCTUnwrap(snapshot.jobs.first)
    XCTAssertEqual(job.customer, "Test customer")
    try await repository.addNote(jobID: job.id, text: " Two coats. ")
    let restarted = PilotRepository(fileURL: url)
    let notes = try await restarted.notes(jobID: job.id)
    XCTAssertEqual(notes.map(\.body), ["Two coats."])
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    XCTAssertEqual(attributes[.protectionKey] as? FileProtectionType, .complete)
  }
  func testConcurrentEnquiriesDoNotOverwriteEachOther() async throws {
    let repository = PilotRepository(fileURL: location())
    async let first: Void = repository.createEnquiry(customer: "First", title: "Painting", site: "")
    async let second: Void = repository.createEnquiry(
      customer: "Second", title: "Plumbing", site: "")
    _ = try await (first, second)
    let snapshot = try await repository.load()
    XCTAssertEqual(Set(snapshot.jobs.map(\.customer)), ["First", "Second"])
  }
  func testCorruptRecordsAreNotReplacedByAnEmptyWorkspace() async throws {
    let url = location()
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let corrupt = Data("invalid stored records".utf8)
    try corrupt.write(to: url)
    do {
      try await PilotRepository(fileURL: url).createEnquiry(customer: "New", title: "Job", site: "")
      XCTFail("Corrupt records must fail closed")
    } catch is DecodingError {}
    XCTAssertEqual(try Data(contentsOf: url), corrupt)
  }
  func testMissingJobsAndInvalidFieldsDoNotWrite() async throws {
    let url = location()
    let repository = PilotRepository(fileURL: url)
    do {
      try await repository.addNote(jobID: "missing", text: "Note")
      XCTFail("A note needs an existing job")
    } catch PilotError.jobUnavailable {}
    do {
      try await repository.createEnquiry(customer: " ", title: "Job", site: "")
      XCTFail("A customer is required")
    } catch PilotError.invalidField {}
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
  }
}
