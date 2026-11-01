import XCTest

@MainActor extension MargaretUITests {
  func testWelcomePortraitAndLandscape() {
    let app = XCUIApplication()
    app.launch()
    XCTAssertTrue(app.buttons["Continue with email"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.textFields["Email"].exists)
    capture(app, name: "Welcome portrait")
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    XCTAssertTrue(app.buttons["Continue with email"].waitForExistence(timeout: 5))
    reveal(app.buttons["Continue with email"], in: app)
    capture(app, name: "Welcome landscape")
    app.buttons["Continue with email"].tap()
    XCTAssertTrue(app.textFields["Email"].waitForExistence(timeout: 5))
    reveal(app.textFields["Email"], in: app)
    capture(app, name: "Sign-in options landscape")
    app.buttons["Back"].tap()
    XCTAssertTrue(app.buttons["Continue with email"].exists)
  }
}
