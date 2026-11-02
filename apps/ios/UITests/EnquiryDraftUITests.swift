import XCTest

@MainActor extension MargaretUITests {
  func testExistingCustomerEnquirySurvivesDismissAndRelaunch() async throws {
    try await enquiryBindingJourney(largeText: false)
  }
  func testExistingCustomerEnquiryWithAccessibilityText() async throws {
    try await enquiryBindingJourney(largeText: true)
  }
  private func enquiryBindingJourney(largeText: Bool) async throws {
    let fixture = try await enquiryFixture()
    let app = XCUIApplication()
    if largeText {
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
      ]
    }
    try await signIn(app, existingEmail: fixture.email)
    app.buttons["Add a job"].tap()
    let choice = app.buttons["Customer record"]
    XCTAssertTrue(choice.waitForExistence(timeout: 5))
    choice.tap()
    let selected = app.buttons[fixture.customer.label]
    XCTAssertTrue(selected.waitForExistence(timeout: 5))
    selected.tap()
    XCTAssertEqual(choice.value as? String, fixture.customer.label)
    XCTAssertFalse(app.textFields["Who’s it for?"].isEnabled)
    let title = "Restored existing-customer enquiry"
    let work = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(work, in: app)
    work.tap()
    work.typeText(title)
    capture(app, name: "Existing customer enquiry keyboard")
    reveal(app.buttons["keyboard-dismiss"], in: app)
    app.buttons["keyboard-dismiss"].tap()
    app.buttons["Close"].tap()
    app.buttons["Continue your draft"].tap()
    try await assertEnquiryCustomer(choice, label: fixture.customer.label)
    capture(app, name: "Existing customer enquiry after sheet dismissal")
    app.buttons["Close"].tap()
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["Continue your draft"].waitForExistence(timeout: 10))
    app.buttons["Continue your draft"].tap()
    try await assertEnquiryCustomer(choice, label: fixture.customer.label)
    XCTAssertEqual(work.value as? String, title)
    XCTAssertFalse(app.textFields["Who’s it for?"].isEnabled)
    capture(app, name: "Existing customer enquiry after relaunch")
    reveal(app.buttons["Save job"], in: app)
    XCTAssertTrue(app.buttons["Save job"].isEnabled)
    app.buttons["Save job"].tap()
    expandCustomerAndAddress(app)
    XCTAssertTrue(app.buttons["job-customer"].waitForExistence(timeout: 10))
    let records: EnquiryExport = try await fixtureRequest(
      "api/export", token: fixture.token, businessID: fixture.business)
    XCTAssertEqual(records.customers.count, 2)
    XCTAssertEqual(records.jobs.count, 1)
    XCTAssertEqual(records.jobs.first?.customerID, fixture.customer.id)
    capture(app, name: "Saved job retains the selected customer")
  }
  private func assertEnquiryCustomer(_ choice: XCUIElement, label: String) async throws {
    for _ in 0..<50 {
      if choice.value as? String == label { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(choice.value as? String, label)
  }
  private func enquiryFixture() async throws -> EnquiryFixture {
    let email = "enquiry-\(UUID().uuidString.prefix(8))@example.test".lowercased()
    struct Empty: Decodable {}
    struct Code: Decodable { let code: String }
    struct Token: Decodable { let token: String }
    struct Created: Decodable { let id: String }
    let _: Empty = try await fixtureRequest(
      "auth/email-otp/send-verification-otp", body: ["email": email, "type": "sign-in"])
    let code: Code = try await fixtureRequest("test/code?email=" + email)
    let token: Token = try await fixtureRequest(
      "auth/sign-in/email-otp", body: ["email": email, "otp": code.code])
    let business: Created = try await fixtureRequest(
      "api/businesses", token: token.token, body: ["name": "Kearney Painting", "country": "IE"])
    let customer: EnquiryCustomer = try await fixtureRequest(
      "api/customers", token: token.token, businessID: business.id,
      body: ["name": "Same name", "site": "North site"])
    let _: EnquiryCustomer = try await fixtureRequest(
      "api/customers", token: token.token, businessID: business.id,
      body: ["name": "Same name", "site": "Other site"])
    return EnquiryFixture(
      email: email, token: token.token, business: business.id, customer: customer)
  }
}

private struct EnquiryCustomer: Decodable {
  let id: String
  let name: String
  let site: String
  var label: String { "\(name) · \(site) · \(id.suffix(6))" }
}
private struct EnquiryFixture {
  let email: String
  let token: String
  let business: String
  let customer: EnquiryCustomer
}
private struct EnquiryExport: Decodable {
  let customers: [EnquiryCustomer]
  let jobs: [EnquiryJob]
}
private struct EnquiryJob: Decodable {
  let customerID: String
  enum CodingKeys: String, CodingKey { case customerID = "customer_id" }
}
