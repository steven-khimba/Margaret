import XCTest

@testable import Margaret

@MainActor final class AddressStoreTests: XCTestCase {
  private func job(customer: String = "a", context: Int = 1, version: Int = 1) -> Job {
    Job(
      id: "job", title: "Work", customer: customer, site: "Original address", status: "enquiry",
      customerID: customer, contextVersion: context, version: version)
  }
  func testAddressSaveBindsExactJobCustomerContextAndVersion() async throws {
    let original = job()
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        XCTAssertEqual(request.httpMethod, "PATCH")
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.path, "/api/jobs/job/address")
        struct Input: Decodable {
          let site: String
          let customerId: String
          let contextVersion: Int
          let version: Int
        }
        let input = try JSONDecoder().decode(Input.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(input.site, "New address D02 XR20")
        XCTAssertEqual(input.customerId, "a")
        XCTAssertEqual(input.contextVersion, 1)
        XCTAssertEqual(input.version, 1)
        let saved = Job(
          id: original.id, title: original.title, customer: original.customer,
          site: input.site, status: original.status, customerID: original.customerID,
          contextVersion: 1, version: 2)
        let response = try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        return (try JSONEncoder().encode(saved), response)
      })
    let store = MargaretStore(session: session)
    store.jobs = [original]
    try await store.saveAddress(job: original, site: "New address D02 XR20")
    XCTAssertEqual(store.jobs.first?.site, "New address D02 XR20")
    XCTAssertEqual(store.jobs.first?.version, 2)
  }
  func testLateAddressReplyCannotReplaceRelinkedCustomer() async throws {
    var release: CheckedContinuation<(Data, URLResponse), Error>?
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { _ in
        try await withCheckedThrowingContinuation { release = $0 }
      })
    let store = MargaretStore(session: session)
    store.jobs = [job()]
    let saving = Task { try await store.saveAddress(job: job(), site: "A address") }
    for _ in 0..<10 { await Task.yield() }
    store.jobs = [job(customer: "b", context: 2, version: 3)]
    let response = try XCTUnwrap(
      HTTPURLResponse(
        url: XCTUnwrap(session.baseURL), statusCode: 200, httpVersion: nil, headerFields: nil))
    try XCTUnwrap(release).resume(returning: (try JSONEncoder().encode(job(version: 2)), response))
    try await saving.value
    XCTAssertEqual(store.jobs.first?.customerID, "b")
    XCTAssertEqual(store.jobs.first?.contextVersion, 2)
    XCTAssertEqual(store.jobs.first?.version, 3)
  }
}
