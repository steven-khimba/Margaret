import XCTest

@MainActor extension MargaretUITests {
  func testLearningReviewKeyboardAndErrors() async throws {
    let app = XCUIApplication()
    try await signIn(app)
    app.buttons["Settings"].tap()
    let memoryLink = app.buttons["What Margaret remembers"]
    reveal(memoryLink, in: app)
    XCTAssertTrue(memoryLink.waitForExistence(timeout: 5))
    memoryLink.tap()
    let preference = app.textFields["Preference"]
    reveal(preference, in: app)
    capture(app, name: "Learning empty and disabled")
    preference.tap()
    preference.typeText("Keep summaries brief")
    capture(app, name: "Learning keyboard")
    reveal(app.buttons["Confirm and remember"], in: app)
    app.buttons["Confirm and remember"].tap()
    XCTAssertTrue(app.staticTexts["Keep summaries brief"].waitForExistence(timeout: 5))
    capture(app, name: "Learning confirmed memory")
    reveal(app.buttons["Edit"], in: app)
    app.buttons["Edit"].tap()
    XCTAssertTrue(app.staticTexts["Correct memory"].waitForExistence(timeout: 5))
    capture(app, name: "Memory correction sheet")
    app.buttons["Close correction"].tap()
    let conversations = app.buttons["Conversations and drafts"]
    reveal(conversations, in: app)
    conversations.tap()
    let message = app.textFields["Message"]
    reveal(message, in: app)
    capture(app, name: "Conversation disabled action")
    message.tap()
    message.typeText("Keep it brief")
    capture(app, name: "Conversation keyboard")
    reveal(app.buttons["Ask Margaret"], in: app)
    app.buttons["Ask Margaret"].tap()
    XCTAssertTrue(
      app.staticTexts["The request could not be completed. Please try again."].waitForExistence(
        timeout: 5))
    reveal(app.staticTexts["The request could not be completed. Please try again."], in: app)
    capture(app, name: "Conversation unavailable error")
  }
}
