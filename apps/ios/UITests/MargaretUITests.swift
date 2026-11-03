import XCTest

@MainActor final class MargaretUITests: XCTestCase {
  var testBase: String {
    ProcessInfo.processInfo.environment["MARGARET_NATIVE_TEST_URL"] ?? "http://127.0.0.1:8799"
  }
  func capture(_ app: XCUIApplication, name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  func openNewJob(_ app: XCUIApplication) {
    let options = app.buttons["jobs-options"]
    XCTAssertTrue(options.waitForExistence(timeout: 10))
    reveal(options, in: app)
    XCTAssertFalse(app.buttons["New job"].exists)
    capture(app, name: "Home with New job in options")
    options.tap()
    let create = app.buttons["New job"]
    XCTAssertTrue(create.waitForExistence(timeout: 5))
    XCTAssertTrue(create.isEnabled)
    capture(app, name: "Jobs options with New job")
    create.tap()
    XCTAssertTrue(app.textFields["job-customer"].waitForExistence(timeout: 5))
  }

  func expandCustomerAndAddress(_ app: XCUIApplication) {
    let disclosure = app.buttons["job-customer-disclosure"]
    XCTAssertTrue(disclosure.waitForExistence(timeout: 10))
    reveal(disclosure, in: app)
    if disclosure.value as? String == "Collapsed" { disclosure.tap() }
    XCTAssertEqual(disclosure.value as? String, "Expanded")
  }

  func signIn(
    _ app: XCUIApplication, existingEmail: String? = nil, prepareCalling: Bool = true,
    resetCallingSetup: Bool = false
  ) async throws {
    app.launchEnvironment["MARGARET_AUTH_URL"] = testBase
    app.launch()
    XCTAssertTrue(app.staticTexts["Margaret."].waitForExistence(timeout: 10))
    if app.buttons["Settings"].waitForExistence(timeout: 2) {
      app.buttons["Settings"].tap()
      reveal(app.buttons["Sign out"], in: app)
      app.buttons["Sign out"].tap()
    }
    if resetCallingSetup {
      app.terminate()
      app.resetAuthorizationStatus(for: .microphone)
      app.resetAuthorizationStatus(for: .camera)
      app.launchEnvironment["MARGARET_TEST_CALLING_SETUP"] = "1"
      app.launch()
    }
    XCTAssertTrue(app.buttons["Continue with email"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["A little less admin."].exists)
    XCTAssertFalse(app.staticTexts["Your jobs and notes, together."].exists)
    for provider in ["Apple", "Google", "Microsoft"] {
      XCTAssertTrue(app.buttons["Continue with \(provider)"].exists)
    }
    capture(app, name: "Welcome sign-in buttons")
    reveal(app.buttons["Continue with email"], in: app)
    app.buttons["Continue with email"].tap()
    XCTAssertTrue(app.staticTexts["Sign in with email"].waitForExistence(timeout: 5))
    capture(app, name: "Email sign-in screen")
    XCTAssertFalse(app.buttons["New job"].exists)
    let email = existingEmail ?? "native-\(UUID().uuidString.prefix(8))@example.test".lowercased()
    reveal(app.textFields["Email"], in: app)
    app.textFields["Email"].tap()
    app.textFields["Email"].typeText(email)
    app.buttons["Back"].tap()
    app.buttons["Continue with email"].tap()
    XCTAssertEqual(app.textFields["Email"].value as? String, email)
    reveal(app.buttons["Email me a code"], in: app)
    app.buttons["Email me a code"].tap()
    XCTAssertTrue(app.textFields["Sign-in code"].waitForExistence(timeout: 10))
    capture(app, name: "Email code")
    struct Code: Decodable { let code: String }
    let url = try XCTUnwrap(URL(string: testBase + "/test/code?email=" + email))
    let (data, _) = try await URLSession.shared.data(from: url)
    let code = try JSONDecoder().decode(Code.self, from: data).code
    app.textFields["Sign-in code"].tap()
    app.textFields["Sign-in code"].typeText(code)
    reveal(app.buttons["Sign in"], in: app)
    app.buttons["Sign in"].tap()
    if !prepareCalling { return }
    finishCallingSetup(app)
    finishBusinessSelection(app)
  }

  func finishBusinessSelection(_ app: XCUIApplication) {
    if app.textFields["Business name"].waitForExistence(timeout: 5) {
      capture(app, name: "Business setup")
      app.textFields["Business name"].tap()
      app.textFields["Business name"].typeText("Kearney Painting")
      reveal(app.buttons["Set up my business"], in: app)
      capture(app, name: "Business setup keyboard")
      app.buttons["Set up my business"].tap()
    }
    if app.buttons["Kearney Painting"].waitForExistence(timeout: 2) {
      capture(app, name: "Choose a business")
      app.buttons["Kearney Painting"].tap()
    }
    XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
  }

  func testDraftRecoverySaveFeedbackAndSignOut() async throws {
    let app = XCUIApplication()
    try await signIn(app)
    verifyUnavailableCall(app)
    verifyEnquiryRecovery(app)
    try await verifyNoteRecovery(app)
    verifyJobsList(app)
    verifySignOut(app)
  }

  func verifyEnquiryRecovery(_ app: XCUIApplication) {
    capture(app, name: "Your jobs")
    let title = "Hall and stairs"
    openNewJob(app)
    capture(app, name: "Empty job form")
    let customer = app.textFields["Who’s it for?"]
    customer.tap()
    customer.typeText("Aoife Murphy")
    let work = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(work, in: app)
    work.tap()
    work.typeText(String(title))
    capture(app, name: "Add a job")
    if app.keyboards.firstMatch.exists {
      reveal(app.buttons["keyboard-dismiss"], in: app)
      app.buttons["keyboard-dismiss"].tap()
    }
    app.buttons["Close"].tap()
    XCTAssertTrue(app.buttons["jobs-options"].waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["jobs-options"].waitForExistence(timeout: 10))
    openNewJob(app)
    XCTAssertEqual(work.value as? String, String(title))
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    XCTAssertTrue(app.staticTexts["Job"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.staticTexts["Job saved. Add a note whenever you’re ready."].exists)
    XCTAssertFalse(app.staticTexts["Enquiry"].exists)
    XCTAssertFalse(app.textViews["Site note"].exists)
    capture(app, name: "New notebook without enquiry tag")
    expandCustomerAndAddress(app)
    let customerLink = app.buttons["job-customer"]
    reveal(customerLink, in: app)
    customerLink.tap()
    XCTAssertTrue(app.staticTexts["Customer record"].waitForExistence(timeout: 5))
    capture(app, name: "Notebook customer link sheet")
    app.buttons["Close"].tap()
  }

  private func verifyJobsList(_ app: XCUIApplication) {
    app.buttons["Back"].tap()
    openNewJob(app)
    app.textFields["Who’s it for?"].tap()
    app.textFields["Who’s it for?"].typeText("Conor Byrne")
    let work = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(work, in: app)
    work.tap()
    work.typeText("Kitchen touch-ups")
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    XCTAssertTrue(app.staticTexts["Job"].waitForExistence(timeout: 10))
    app.buttons["Back"].tap()
    XCTAssertTrue(app.staticTexts["Jobs"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["Other jobs"].exists)
    XCTAssertFalse(app.staticTexts["Pick up where you left off"].exists)
    XCTAssertFalse(app.buttons["New job"].exists)
    XCTAssertTrue(app.buttons["jobs-options"].exists)
    XCTAssertEqual(app.staticTexts.matching(identifier: "Hall and stairs").count, 1)
    XCTAssertEqual(app.staticTexts.matching(identifier: "Kitchen touch-ups").count, 1)
    capture(app, name: "Jobs with creation in options")
    app.buttons["resume-job"].tap()
  }

  func verifySignOut(_ app: XCUIApplication) {
    app.buttons["Back"].tap()
    app.buttons["Settings"].tap()
    capture(app, name: "Your account")
    app.buttons["Sign out"].tap()
    XCTAssertTrue(app.buttons["Continue with email"].waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["Continue with email"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["New job"].exists)
  }

  func testLargeTextLayout() async throws {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UIPreferredContentSizeCategoryName",
      "UICTContentSizeCategoryAccessibilityXXXL"
    ]
    try await signIn(app)
    capture(app, name: "Large text home")
    verifyUnavailableCall(app)
    verifyEnquiryRecovery(app)
    try await verifyNoteRecovery(app)
    verifySignOut(app)
  }

  func testBusinessChoice() async throws {
    let email = "choice-\(UUID().uuidString.prefix(8))@example.test".lowercased()
    struct Empty: Decodable {}
    struct Code: Decodable { let code: String }
    struct Token: Decodable { let token: String }
    let _: Empty = try await fixtureRequest(
      "auth/email-otp/send-verification-otp",
      body: ["email": email, "type": "sign-in"])
    let code: Code = try await fixtureRequest("test/code?email=" + email)
    let token: Token = try await fixtureRequest(
      "auth/sign-in/email-otp",
      body: ["email": email, "otp": code.code])
    let _: Empty = try await fixtureRequest(
      "api/businesses", token: token.token,
      body: ["name": "Kearney Painting", "country": "IE"])
    let _: Empty = try await fixtureRequest("test/second-membership", token: token.token, body: [:])
    let app = XCUIApplication()
    try await signIn(app, existingEmail: email)
    capture(app, name: "Selected business home")
    app.buttons["Settings"].tap()
    XCTAssertTrue(app.staticTexts["Kearney Painting"].exists)
    capture(app, name: "Selected business account")
    app.buttons["Sign out"].tap()
    XCTAssertTrue(app.buttons["Continue with email"].waitForExistence(timeout: 5))
  }

}

@MainActor extension MargaretUITests {
  private func verifyUnavailableCall(_ app: XCUIApplication) {
    let button = app.buttons["call-margaret"]
    XCTAssertTrue(button.isHittable)
    capture(app, name: "Voice first home")
    button.tap()
    XCTAssertTrue(app.staticTexts["Couldn’t connect"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.staticTexts[
        "Calling Margaret isn’t set up yet. Your jobs and written notes are available."
      ].exists)
    XCTAssertFalse(app.buttons["Mute"].isEnabled)
    XCTAssertFalse(app.buttons["Speaker"].isEnabled)
    capture(app, name: "Calling unavailable without a server key")
    app.buttons["Done"].tap()
    XCTAssertTrue(button.waitForExistence(timeout: 5))
  }

  func openNoteEditor(_ app: XCUIApplication) {
    let add = app.buttons["open-note-editor"]
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    reveal(add, in: app)
    add.tap()
    XCTAssertTrue(app.textViews["Site note"].waitForExistence(timeout: 5))
  }

  func reveal(_ element: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<8 {
      let dismiss = app.buttons["keyboard-dismiss"]
      if app.keyboards.firstMatch.exists && dismiss.isHittable
        && element.identifier != "keyboard-dismiss" {
        dismiss.tap()
      }
      if element.exists && element.isHittable { return }
      let scroll =
        app.scrollViews.allElementsBoundByIndex.first { $0.isHittable }
        ?? app.scrollViews.firstMatch
      let frame = scroll.frame
      // Accessibility reports the full scroll frame even when the keyboard
      // covers it. Drag in the visible content lane, not on the keyboard.
      let bottom =
        app.keyboards.firstMatch.exists
        ? min(frame.maxY, app.keyboards.firstMatch.frame.minY) : frame.maxY
      let top = frame.minY + 20
      // The scroll frame includes the sheet’s rounded bottom corners.
      let lower = max(top + 20, bottom - 80)
      let origin = app.coordinate(withNormalizedOffset: .zero)
      // Use the page margin so multiline text fields do not consume the swipe.
      let lane = frame.minX + 12
      let upperPoint = origin.withOffset(CGVector(dx: lane, dy: top))
      let lowerPoint = origin.withOffset(CGVector(dx: lane, dy: lower))
      if element.exists && element.frame.maxY < frame.minY {
        upperPoint.press(forDuration: 0.05, thenDragTo: lowerPoint)
      } else {
        lowerPoint.press(forDuration: 0.05, thenDragTo: upperPoint)
      }
    }
    let hierarchy = XCTAttachment(string: app.debugDescription)
    hierarchy.name = "Unreachable control: \(element.identifier)"
    add(hierarchy)
    capture(app, name: "Unreachable control")
    XCTAssertTrue(element.exists && element.isHittable)
  }

  func fixtureRequest<T: Decodable>(
    _ path: String, token: String? = nil, businessID: String? = nil, body: [String: String]? = nil
  ) async throws -> T {
    var request = URLRequest(url: try XCTUnwrap(URL(string: testBase + "/" + path)))
    request.httpShouldHandleCookies = false
    if let body {
      request.httpMethod = "POST"
      request.httpBody = try JSONEncoder().encode(body)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    if let businessID { request.setValue(businessID, forHTTPHeaderField: "X-Business-Id") }
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = try XCTUnwrap((response as? HTTPURLResponse)?.statusCode)
    XCTAssertTrue(
      (200..<300).contains(status),
      "Fixture request \(path.split(separator: "?")[0]) returned \(status)")
    return try JSONDecoder().decode(T.self, from: data)
  }

}
