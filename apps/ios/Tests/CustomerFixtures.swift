import XCTest
@testable import Margaret

@MainActor final class CustomerFixture {
  var customer = CustomerRecord(
    id: "customer", name: "Mary Byrne", email: "mary@example.test",
    site: "Leinster House, Kildare Street, Dublin 2, D02 XR20", phone: "+447700900123", version: 1)
  var job = Job(
    id: "job", title: "Three large oak trees", customer: "Mary Byrne", site: "Different job address",
    status: "enquiry", customerID: "customer", contextVersion: 1, version: 1)
  var failRead = false
  var loseSaveReply = false
  var delayRead = false
  var pendingRead: CheckedContinuation<(Data, URLResponse), Error>?
  var requests: [URLRequest] = []
  var saves = 0
  func workspace() -> MargaretStore {
    let session = AuthSession(
      serviceURL: URL(string: "https://customer-\(UUID().uuidString).example.test"),
      transport: { [self] request in
        requests.append(request)
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        let data: Data
        switch url.path {
        case "/api/jobs/job": data = try JSONEncoder().encode(job)
        case "/api/customers/customer":
          if request.httpMethod == "PATCH" {
            saves += 1
            let input = try JSONDecoder().decode(CustomerDraft.self, from: XCTUnwrap(request.httpBody))
            XCTAssertEqual(input.version, customer.version)
            customer = CustomerRecord(
              id: customer.id, name: input.name, email: input.email, site: input.site,
              phone: input.phone, version: input.version + 1)
            job = Job(id: job.id, title: job.title, customer: input.name, site: job.site,
              status: job.status, customerID: job.customerID, contextVersion: job.contextVersion,
              version: (job.version ?? 1) + 1)
            if loseSaveReply { throw URLError(.networkConnectionLost) }
          } else {
            if failRead { throw URLError(.notConnectedToInternet) }
            if delayRead { return try await withCheckedThrowingContinuation { pendingRead = $0 } }
          }
          data = try JSONEncoder().encode(customer)
        case "/api/bootstrap": data = try JSONEncoder().encode(["jobs": [job]])
        default: throw URLError(.badURL)
        }
        return (data, response)
      })
    session.user = AuthUser(id: "fixture-owner", email: "owner@example.test")
    session.businessID = "business"
    session.businesses = [Business(id: "business", name: "Fixture business", role: "owner")]
    let workspace = MargaretStore(session: session)
    workspace.jobs = [job]
    return workspace
  }
}
