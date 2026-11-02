import XCTest

@MainActor extension MargaretUITests {
  private func selectWorkDuration(_ app: XCUIApplication) {
    let duration = app.buttons["job-duration"]
    reveal(duration, in: app)
    duration.tap()
    app.buttons["8 hr"].tap()
    capture(app, name: "Eight hour job duration")
  }
  func testPlannedTimePersistsAndCanBeCleared() async throws {
    let app = XCUIApplication()
    try await signIn(app)
    app.buttons["Add a job"].tap()
    app.textFields["Who’s it for?"].tap()
    app.textFields["Who’s it for?"].typeText("Test venue")
    let title = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(title, in: app)
    title.tap()
    title.typeText("Repair patio")
    let toggle = app.switches["job-planned-toggle"]
    reveal(toggle, in: app)
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    XCTAssertEqual(toggle.value as? String, "1")
    let date = app.datePickers["job-planned-date"]
    reveal(date, in: app)
    XCTAssertTrue(date.exists)
    capture(app, name: "New job planned date and time")
    date.tap()
    capture(app, name: "Planned date calendar")
    app.staticTexts["Add a job"].tap()
    let time = app.datePickers["job-planned-time"]
    reveal(time, in: app)
    time.tap()
    capture(app, name: "Planned time picker")
    app.staticTexts["Add a job"].tap()
    selectWorkDuration(app)
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    XCTAssertTrue(app.buttons["job-schedule"].waitForExistence(timeout: 5))
    capture(app, name: "Job has a saved planned time")
    app.buttons["job-schedule"].tap()
    XCTAssertTrue(app.buttons["Save planned time"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Save planned time"].isEnabled)
    XCTAssertEqual(toggle.value as? String, "1")
    reveal(app.buttons["job-duration"], in: app)
    XCTAssertEqual(app.buttons["job-duration"].value as? String, "8 hr")
    capture(app, name: "Saved planned time sheet")
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    XCTAssertEqual(toggle.value as? String, "0")
    app.buttons["Save planned time"].tap()
    XCTAssertTrue(app.buttons["job-schedule"].waitForExistence(timeout: 5))
    app.buttons["job-schedule"].tap()
    XCTAssertTrue(toggle.waitForExistence(timeout: 5))
    XCTAssertEqual(toggle.value as? String, "0")
    capture(app, name: "Planned time cleared without changing customer")
    app.buttons["Close"].tap()
    verifySignOut(app)
  }
}
