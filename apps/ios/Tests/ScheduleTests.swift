import XCTest

@testable import Margaret

@MainActor final class ScheduleTests: XCTestCase {
  func testLegacyDraftsDecodeAndNewPlannedTimeSurvivesRestart() throws {
    let old = try JSONDecoder().decode(
      EnquiryDraft.self,
      from: Data("{\"customer\":\"Venue\",\"title\":\"Gate\",\"site\":\"Dublin\"}".utf8))
    XCTAssertNil(old.scheduledAt)
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(
      path: "draft.json")
    let memory = WorkspaceMemory(fileURL: file)
    var draft = old
    draft.scheduledAt = "2026-11-05T09:00:00Z"
    memory.enquiry = draft
    XCTAssertEqual(WorkspaceMemory(fileURL: file).enquiry, draft)
    XCTAssertEqual(
      JobDate.parse("2027-07-05T09:00:00+01:00"), JobDate.parse("2027-07-05T08:00:00Z"))
  }
  func testScheduleSaveBindsCustomerAndVersionAndEncodesNullForClear() async throws {
    var requests = 0
    let original = WeatherFixtures.job()
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        requests += 1
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(request.httpMethod, "PATCH")
        XCTAssertEqual(url.path, "/api/jobs/weather-job/schedule")
        struct Input: Decodable {
          let customerId: String
          let contextVersion: Int
          let version: Int
          let scheduledAt: String?
          let timeZone: String
        }
        let input = try JSONDecoder().decode(Input.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(input.customerId, "customer-a")
        XCTAssertEqual(input.contextVersion, 1)
        XCTAssertEqual(input.version, requests)
        XCTAssertEqual(input.timeZone, "Europe/Dublin")
        if requests == 2 {
          let body = try XCTUnwrap(String(data: XCTUnwrap(request.httpBody), encoding: .utf8))
          XCTAssertTrue(body.contains("\"scheduledAt\":null"))
        }
        var saved = original
        saved.scheduledAt = input.scheduledAt
        saved.version = requests + 1
        let response = try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        return (try JSONEncoder().encode(saved), response)
      })
    let store = MargaretStore(session: session)
    store.jobs = [original]
    let date = WeatherFixtures.now.addingTimeInterval(7200)
    try await store.saveSchedule(job: original, date: date)
    let saved = try XCTUnwrap(store.jobs.first)
    XCTAssertEqual(saved.plannedDate, date)
    try await store.saveSchedule(job: saved, date: nil)
    XCTAssertNil(store.jobs.first?.scheduledAt)
  }
}
