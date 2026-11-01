import XCTest

@testable import Margaret

@MainActor final class LearningTests: XCTestCase {
  func testCustomerAndJobContextRemainDistinct() throws {
    let customer = LearningSelection(customerId: "customer-a")
    let job = LearningSelection(jobId: "job-b")
    XCTAssertNotEqual(customer, job)
    XCTAssertEqual(customer.query.first?.name, "customerId")
    XCTAssertEqual(customer.query.first?.value, "customer-a")
    XCTAssertEqual(job.query.first?.name, "jobId")
    XCTAssertTrue(LearningSelection().query.isEmpty)
  }
  func testVoiceOfferIncludesSelectedContextAndExclusion() async throws {
    var api = VoiceAPI { path, _, body in
      XCTAssertEqual(path, "api/voice/sessions")
      let offer = try XCTUnwrap(body as? VoiceOffer)
      XCTAssertEqual(offer.context.customerId, "customer-a")
      XCTAssertTrue(offer.excludeLearning)
      return Data("{\"operation\":\"test\",\"sdp\":\"v=0 answer\",\"expiresAt\":123}".utf8)
    }
    api.context = LearningSelection(customerId: "customer-a")
    api.excludeLearning = true
    let answer = try await api.connect(operation: "test", sdp: "v=0 offer")
    XCTAssertEqual(answer.operation, "test")
  }
  func testNativeRequestEncodesScopeAsQueryAndPreservesOperationKey() async throws {
    let session = AuthSession(
      serviceURL: URL(string: "https://margaret.example"),
      transport: { request in
        XCTAssertEqual(request.url?.path, "/api/learning/memories")
        XCTAssertEqual(
          URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?
            .queryItems?.first?.value, "customer/a & b")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "stable-operation")
        let response = try XCTUnwrap(
          HTTPURLResponse(
            url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil))
        return (Data("{\"ok\":true}".utf8), response)
      })
    let _: LearningOK = try await session.request(
      "api/learning/memories", query: LearningSelection(customerId: "customer/a & b").query,
      key: "stable-operation")
  }
}
