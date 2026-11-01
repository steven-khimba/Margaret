import XCTest

@MainActor final class AppleSignInUITests: XCTestCase {
  private func capture(_ app: XCUIApplication, name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  func testNativeAppleAuthorizationPresentation() {
    let app = XCUIApplication()
    app.launchEnvironment["MARGARET_AUTH_URL"] = "http://127.0.0.1:8799"
    app.launch()
    XCTAssertTrue(app.buttons["Continue with Apple"].waitForExistence(timeout: 10))
    app.buttons["Continue with Apple"].tap()
    // The isolated simulator has no Apple account. This OS prompt is native,
    // and closing it must return control without opening the OAuth browser.
    let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let alert = system.alerts.firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout: 10))
    let title = NSPredicate(format: "label BEGINSWITH %@", "Sign in to your Apple")
    XCTAssertTrue(alert.staticTexts.matching(title).firstMatch.exists)
    XCTAssertTrue(alert.buttons["Settings"].exists)
    XCTAssertFalse(app.webViews.firstMatch.exists)
    capture(app, name: "Native Apple authorization")
    alert.buttons["Close"].tap()
    let enabled = NSPredicate(format: "enabled == true")
    expectation(for: enabled, evaluatedWith: app.buttons["Continue with email"])
    waitForExpectations(timeout: 10)
    XCTAssertTrue(app.buttons["Continue with email"].isHittable)
    capture(app, name: "Welcome after native Apple dismissal")
  }
}
