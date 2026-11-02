import XCTest

@MainActor extension MargaretUITests {
  func testForgetMemoriesFromSettings() async throws {
    try await forgetMemoriesJourney(large: false)
  }
  func testForgetMemoriesWithAccessibilityText() async throws {
    try await forgetMemoriesJourney(large: true)
  }
  private func forgetMemoriesJourney(large: Bool) async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    if large {
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
      ]
    }
    try await signIn(app)
    app.buttons["Settings"].tap()
    XCTAssertFalse(app.buttons["What Margaret remembers"].exists)
    let forget = app.buttons["forget-memories"]
    reveal(forget, in: app)
    capture(app, name: "Forget memories settings \(large)")
    forget.tap()
    XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
    capture(app, name: "Forget memories confirmation \(large)")
    app.buttons["Cancel"].tap()
    XCTAssertFalse(app.staticTexts["Memories forgotten."].exists)
    forget.tap()
    let confirm = app.alerts.buttons.matching(identifier: "Forget memories").firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    let result = app.staticTexts["Memories forgotten."]
    XCTAssertTrue(result.waitForExistence(timeout: 10))
    reveal(result, in: app)
    capture(app, name: "Forget memories completed \(large)")
    XCTAssertFalse(app.textFields["Preference"].exists)
  }
}
