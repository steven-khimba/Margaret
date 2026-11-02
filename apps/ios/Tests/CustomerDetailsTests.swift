import XCTest
@testable import Margaret

@MainActor final class CustomerDetailsTests: XCTestCase {
  func testReadUsesExactLinkedCustomerAndEditingKeepsTheJobAndDraftContext() async throws {
    let fixture = CustomerFixture()
    let workspace = fixture.workspace()
    workspace.memory.updateNote(job: fixture.job, text: "Unfinished note for this customer")
    defer { workspace.memory.notes[fixture.job.id] = nil }
    let details = CustomerDetails(workspace: workspace, job: fixture.job)
    await details.load()
    XCTAssertEqual(details.customer?.id, fixture.customer.id)
    XCTAssertEqual(fixture.requests.map { $0.httpMethod }, ["GET", "GET"])
    let query = try XCTUnwrap(URLComponents(
      url: XCTUnwrap(fixture.requests.first?.url), resolvingAgainstBaseURL: false))
    XCTAssertEqual(query.queryItems?.first(where: { $0.name == "customerId" })?.value, "customer")
    XCTAssertEqual(query.queryItems?.first(where: { $0.name == "contextVersion" })?.value, "1")
    var draft = CustomerDraft(try XCTUnwrap(details.customer))
    draft.name = "Mary O’Brien"
    draft.phone = "+447700900456"
    draft.site = "Corrected home address"
    let saved = await details.save(draft)
    XCTAssertTrue(saved)
    XCTAssertEqual(details.customer?.version, 2)
    XCTAssertEqual(workspace.jobs.first?.customer, "Mary O’Brien")
    XCTAssertEqual(workspace.jobs.first?.site, "Different job address")
    XCTAssertEqual(workspace.jobs.first?.contextVersion, 1)
    XCTAssertEqual(workspace.memory.notes[fixture.job.id], "Unfinished note for this customer")
    XCTAssertEqual(workspace.memory.noteContext(jobID: fixture.job.id)?.customerId, "customer")
  }

  func testLostSaveReplyRequiresReloadBeforeFurtherMutation() async throws {
    let fixture = CustomerFixture()
    let details = CustomerDetails(workspace: fixture.workspace(), job: fixture.job)
    await details.load()
    var draft = CustomerDraft(try XCTUnwrap(details.customer))
    draft.name = "Corrected name"
    fixture.loseSaveReply = true
    let saved = await details.save(draft)
    XCTAssertFalse(saved)
    XCTAssertTrue(details.requiresReload)
    let retried = await details.save(draft)
    XCTAssertFalse(retried)
    XCTAssertEqual(fixture.saves, 1)
    await details.load()
    XCTAssertFalse(details.requiresReload)
    XCTAssertEqual(details.customer?.name, draft.name)
    XCTAssertEqual(details.customer?.version, 2)
  }

  func testLateReadDoesNotExposeAnEarlierCustomerAfterRelinking() async throws {
    let fixture = CustomerFixture()
    fixture.delayRead = true
    let workspace = fixture.workspace()
    let details = CustomerDetails(workspace: workspace, job: fixture.job)
    let loading = Task { await details.load() }
    for _ in 0..<20 { await Task.yield() }
    workspace.jobs = [Job(id: "job", title: "Work", customer: "Another customer", site: "",
      status: "enquiry", customerID: "replacement", contextVersion: 2, version: 2)]
    let response = try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(workspace.session.baseURL),
      statusCode: 200, httpVersion: nil, headerFields: nil))
    try XCTUnwrap(fixture.pendingRead).resume(returning: (try JSONEncoder().encode(fixture.customer), response))
    await loading.value
    XCTAssertNil(details.customer)
    XCTAssertFalse(details.loading)
  }

  func testContactLinksUseOnlyCanonicalNumbersAndAnEncodedDefaultNavigationDestination() throws {
    XCTAssertEqual(CustomerContact.call("+447700900123")?.absoluteString, "tel:+447700900123")
    XCTAssertEqual(CustomerContact.whatsapp("+447700900123")?.absoluteString, "https://wa.me/447700900123")
    for phone in ["", "07700900123", "+447700900123\n", "tel:+447700900123", "+447700900123;ext=99"] {
      XCTAssertNil(CustomerContact.call(phone))
      XCTAssertNil(CustomerContact.whatsapp(phone))
    }
    let address = "Mary’s gate & yard, Dublin 2 #1"
    let url = try XCTUnwrap(CustomerContact.directions(address))
    let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
    XCTAssertEqual(parts.scheme, "geo-navigation")
    XCTAssertEqual(parts.path, "/directions")
    XCTAssertEqual(parts.queryItems, [URLQueryItem(name: "destination", value: address)])
    XCTAssertNil(CustomerContact.directions("  "))
  }
}
