import XCTest

@MainActor final class MargaretUITests: XCTestCase {
  private func capture(_ app: XCUIApplication, name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  func testEnquiryAndNoteRemainAfterRelaunch() async throws {
    let app = XCUIApplication()
    app.launchEnvironment["MARGARET_AUTH_URL"] = "http://127.0.0.1:8799"
    app.launch()
    XCTAssertTrue(app.navigationBars["Margaret."].waitForExistence(timeout: 10))
    if app.buttons["Sign out"].waitForExistence(timeout: 2) { app.buttons["Sign out"].tap() }
    XCTAssertTrue(app.buttons["Continue with Apple"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Continue with Google"].exists)
    XCTAssertTrue(app.buttons["Continue with Microsoft"].exists)
    XCTAssertFalse(app.buttons["New enquiry"].exists)
    capture(app, name: "Required sign in")
    app.textFields["Email"].tap()
    app.textFields["Email"].typeText("native@example.test")
    app.buttons["Email me a code"].tap()
    XCTAssertTrue(app.textFields["Sign-in code"].waitForExistence(timeout: 10))
    struct Code: Decodable { let code: String }
    let url = try XCTUnwrap(URL(string: "http://127.0.0.1:8799/test/code?email=native@example.test"))
    let (data, _) = try await URLSession.shared.data(from: url)
    let code = try JSONDecoder().decode(Code.self, from: data).code
    app.textFields["Sign-in code"].tap()
    app.textFields["Sign-in code"].typeText(code)
    app.buttons["Sign in"].tap()
    if app.textFields["Business name"].waitForExistence(timeout: 5) {
      app.textFields["Business name"].tap()
      app.textFields["Business name"].typeText("Native test business")
      app.buttons["Create workspace"].tap()
    }
    XCTAssertTrue(app.buttons["New enquiry"].waitForExistence(timeout: 10))
    let title = "Pilot job " + UUID().uuidString.prefix(8)
    app.buttons["New enquiry"].tap()
    app.textFields["Customer"].tap()
    app.textFields["Customer"].typeText("Pilot customer")
    let work =
      app.textFields["Work requested"].exists
      ? app.textFields["Work requested"] : app.textViews["Work requested"]
    work.tap()
    work.typeText(String(title))
    capture(app, name: "Enquiry form")
    app.buttons["Save enquiry"].tap()
    let row = app.staticTexts[String(title)]
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    row.tap()
    let editor = app.textViews["Site note"]
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    editor.tap()
    editor.typeText("Prepare walls and apply two coats.")
    app.buttons["Save note"].tap()
    XCTAssertTrue(
      app.staticTexts["Prepare walls and apply two coats."].waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    capture(app, name: "Jobs after relaunch")
    row.tap()
    XCTAssertTrue(
      app.staticTexts["Prepare walls and apply two coats."].waitForExistence(timeout: 5))
    capture(app, name: "Saved site note")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["Sign out"].tap()
    XCTAssertTrue(app.buttons["Continue with Apple"].waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["Continue with Apple"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["New enquiry"].exists)
  }
}
