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

@MainActor extension LearningTests {
  func testForgetMemoriesRetainsOperationAfterAnUncertainReply() async throws {
    var operations: [String] = []
    var attempt = 0
    let model = ForgetMemoriesModel(
      api: DocumentAPI { path, method, data, _, _ in
        XCTAssertEqual(path, "api/learning/forget")
        XCTAssertEqual(method, "POST")
        let input = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(data))
        operations.append(try XCTUnwrap(input["operation"]))
        attempt += 1
        if attempt == 1 { throw URLError(.networkConnectionLost) }
        return Data(#"{"ok":true,"forgotten":3}"#.utf8)
      })
    await model.forget()
    XCTAssertNotNil(model.error)
    XCTAssertFalse(model.forgotten)
    await model.forget()
    XCTAssertNil(model.error)
    XCTAssertTrue(model.forgotten)
    XCTAssertEqual(operations[0], operations[1])
    await model.forget()
    XCTAssertNotEqual(operations[1], operations[2])
  }
}
