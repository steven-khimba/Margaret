import XCTest

@MainActor extension MargaretUITests {
  func testArchiveCancelRestoreAndPreserveNotes() async throws {
    try await archiveJourney(large: false)
  }
  func testArchiveAndRestoreWithAccessibilityText() async throws {
    try await archiveJourney(large: true)
  }
  private func archiveJourney(large: Bool) async throws {
    print("ARCHIVE_NATIVE_FIXTURE_ORIGIN \(testBase)")
    let app = XCUIApplication()
    if large {
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
      ]
    }
    try await signIn(app)
    reveal(app.buttons["Archived jobs"], in: app)
    app.buttons["Archived jobs"].tap()
    XCTAssertTrue(
      app.staticTexts[
        "No archived jobs. Jobs you archive will stay here with their notes and documents."
      ].waitForExistence(timeout: 10))
    capture(app, name: "Archived jobs empty \(large)")
    app.buttons["Back"].tap()
    verifyEnquiryRecovery(app)
    reveal(app.buttons["open-note-editor"], in: app)
    app.buttons["open-note-editor"].tap()
    let note = app.textViews["Site note"]
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.tap()
    note.typeText("Keep the narrow gate clear.")
    if app.buttons["keyboard-dismiss"].exists { app.buttons["keyboard-dismiss"].tap() }
    reveal(app.buttons["Save note"], in: app)
    app.buttons["Save note"].tap()
    XCTAssertTrue(app.buttons["open-note-editor"].waitForExistence(timeout: 10))
    try await archiveCurrentJob(app, large: large)
    try await restoreArchivedJob(app, large: large)
  }
  private func archiveCurrentJob(_ app: XCUIApplication, large: Bool) async throws {
    let archive = app.buttons["archive-job"]
    revealArchiveAction(archive, in: app)
    capture(app, name: "Archive job action \(large)")
    archive.tap()
    let confirm = app.alerts.buttons.matching(identifier: "confirm-job-archive").firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    capture(app, name: "Archive job confirmation \(large)")
    app.buttons["Cancel"].tap()
    XCTAssertTrue(archive.waitForExistence(timeout: 5))
    revealArchiveAction(archive, in: app)
    archive.tap()
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.staticTexts["Hall and stairs"].exists)
    capture(app, name: "Active jobs after archive \(large)")
  }
  private func revealArchiveAction(_ action: XCUIElement, in app: XCUIApplication) {
    reveal(action, in: app)
    let scroll = app.scrollViews.firstMatch
    let footer = app.buttons["open-note-editor"]
    for _ in 0..<8 {
      let bottom = min(scroll.frame.maxY, footer.frame.minY) - 16
      if action.frame.maxY <= bottom { return }
      let origin = app.coordinate(withNormalizedOffset: .zero)
      let start = origin.withOffset(CGVector(dx: 12, dy: bottom - 20))
      let end = origin.withOffset(CGVector(dx: 12, dy: max(scroll.frame.minY + 20, bottom - 180)))
      start.press(forDuration: 0.1, thenDragTo: end)
    }
    XCTFail("Archive job must be fully visible above Add note")
  }
  private func restoreArchivedJob(_ app: XCUIApplication, large: Bool) async throws {
    let confirm = app.alerts.buttons.matching(identifier: "confirm-job-archive").firstMatch
    reveal(app.buttons["Archived jobs"], in: app)
    app.buttons["Archived jobs"].tap()
    let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "archived-job-"))
      .firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    capture(app, name: "Archived jobs populated \(large)")
    reveal(row, in: app)
    row.tap()
    XCTAssertTrue(app.buttons["restore-job"].waitForExistence(timeout: 10))
    reveal(app.staticTexts["Keep the narrow gate clear."], in: app)
    XCTAssertTrue(app.staticTexts["Keep the narrow gate clear."].exists)
    XCTAssertFalse(app.buttons["open-note-editor"].exists)
    capture(app, name: "Archived notebook and restore \(large)")
    reveal(app.buttons["restore-job"], in: app)
    app.buttons["restore-job"].tap()
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    capture(app, name: "Restore job confirmation \(large)")
    confirm.tap()
    XCTAssertTrue(
      app.staticTexts[
        "No archived jobs. Jobs you archive will stay here with their notes and documents."
      ].waitForExistence(timeout: 10))
    app.buttons["Back"].tap()
    let resumed = app.buttons["resume-job"]
    XCTAssertTrue(resumed.waitForExistence(timeout: 10))
    capture(app, name: "Restored active job \(large)")
    resumed.tap()
    XCTAssertTrue(app.buttons["open-note-editor"].waitForExistence(timeout: 10))
  }
}
