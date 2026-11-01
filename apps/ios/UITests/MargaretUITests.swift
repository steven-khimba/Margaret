import XCTest

@MainActor final class MargaretUITests: XCTestCase {
  private func capture(_ app: XCUIApplication, name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<6 {
      if element.exists && element.isHittable { return }
      app.swipeUp()
    }
    XCTAssertTrue(element.exists && element.isHittable)
  }

  private func signIn(_ app: XCUIApplication) async throws {
    app.launchEnvironment["MARGARET_AUTH_URL"] = "http://127.0.0.1:8799"
    app.launch()
    XCTAssertTrue(app.navigationBars["Margaret."].waitForExistence(timeout: 10))
    if app.buttons["Account"].waitForExistence(timeout: 2) {
      app.buttons["Account"].tap()
      app.buttons["Sign out"].tap()
    }
    XCTAssertTrue(app.buttons["Continue with Apple"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["A little less admin."].exists)
    capture(app, name: "Welcome")
    reveal(app.buttons["Continue with Google"], in: app)
    XCTAssertTrue(app.buttons["Continue with Google"].exists)
    reveal(app.buttons["Continue with Microsoft"], in: app)
    XCTAssertTrue(app.buttons["Continue with Microsoft"].exists)
    XCTAssertFalse(app.buttons["Add a job"].exists)
    let email = "native-\(UUID().uuidString.prefix(8))@example.test".lowercased()
    reveal(app.textFields["Email"], in: app)
    app.textFields["Email"].tap()
    app.textFields["Email"].typeText(email)
    reveal(app.buttons["Email me a code"], in: app)
    app.buttons["Email me a code"].tap()
    XCTAssertTrue(app.textFields["Sign-in code"].waitForExistence(timeout: 10))
    struct Code: Decodable { let code: String }
    let url = try XCTUnwrap(URL(string: "http://127.0.0.1:8799/test/code?email=" + email))
    let (data, _) = try await URLSession.shared.data(from: url)
    let code = try JSONDecoder().decode(Code.self, from: data).code
    app.textFields["Sign-in code"].tap()
    app.textFields["Sign-in code"].typeText(code)
    reveal(app.buttons["Sign in"], in: app)
    app.buttons["Sign in"].tap()
    if app.textFields["Business name"].waitForExistence(timeout: 5) {
      app.textFields["Business name"].tap()
      app.textFields["Business name"].typeText("Native test business")
      reveal(app.buttons["Set up my business"], in: app)
      app.buttons["Set up my business"].tap()
    }
    XCTAssertTrue(app.buttons["Account"].waitForExistence(timeout: 10))
  }

  func testDraftRecoverySaveFeedbackAndSignOut() async throws {
    let app = XCUIApplication()
    try await signIn(app)
    capture(app, name: "Your jobs")
    let title = "Hall painting " + UUID().uuidString.prefix(8)
    let add =
      app.buttons["Add a job"].exists
      ? app.buttons["Add a job"] : app.buttons["Continue your draft"]
    add.tap()
    let customer = app.textFields["Who’s it for?"]
    customer.tap()
    customer.typeText("Test customer")
    let work = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    work.tap()
    work.typeText(String(title))
    capture(app, name: "Add a job")
    app.buttons["Close"].tap()
    XCTAssertTrue(app.buttons["Continue your draft"].waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["Continue your draft"].waitForExistence(timeout: 10))
    app.buttons["Continue your draft"].tap()
    XCTAssertEqual(work.value as? String, String(title))
    app.buttons["Save job"].tap()
    XCTAssertTrue(app.navigationBars["Job details"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Job saved. Add a note whenever you’re ready."].exists)
    let editor = app.textViews["Site note"]
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    editor.tap()
    let note = "Prepare walls and apply two coats."
    editor.typeText(note)
    app.buttons["Done"].tap()
    var fail = URLRequest(
      url: try XCTUnwrap(URL(string: "http://127.0.0.1:8799/test/fail-next-note")))
    fail.httpMethod = "POST"
    let (_, response) = try await URLSession.shared.data(for: fail)
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    app.buttons["Save note"].tap()
    XCTAssertTrue(app.buttons["Check saved notes"].waitForExistence(timeout: 5))
    XCTAssertEqual(editor.value as? String, note)
    capture(app, name: "Note kept after connection failure")
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["resume-job"].waitForExistence(timeout: 10))
    capture(app, name: "Pick up where you left off")
    app.buttons["resume-job"].tap()
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    XCTAssertEqual(editor.value as? String, note)
    app.buttons["Clear draft"].tap()
    XCTAssertTrue(app.buttons["Undo"].exists)
    app.buttons["Undo"].tap()
    XCTAssertEqual(editor.value as? String, note)
    app.buttons["Save note"].tap()
    XCTAssertTrue(app.staticTexts["Saved to this job"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts[note].exists)
    capture(app, name: "Saved note")
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["resume-job"].waitForExistence(timeout: 10))
    app.buttons["resume-job"].tap()
    XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
    XCTAssertEqual(editor.value as? String, "")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["Account"].tap()
    app.buttons["Sign out"].tap()
    XCTAssertTrue(app.buttons["Continue with Apple"].waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["Continue with Apple"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Add a job"].exists)
  }

  func testLargeTextLayout() async throws {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UIPreferredContentSizeCategoryName",
      "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    try await signIn(app)
    capture(app, name: "Large text dark home")
    let add =
      app.buttons["Add a job"].exists
      ? app.buttons["Add a job"] : app.buttons["Continue your draft"]
    XCTAssertTrue(add.isHittable)
    add.tap()
    capture(app, name: "Large text dark job form")
    XCTAssertTrue(app.textFields["Who’s it for?"].exists)
    app.buttons["Close"].tap()
  }
}
