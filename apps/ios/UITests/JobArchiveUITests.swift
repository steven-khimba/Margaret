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
    openArchivedJobs(app, large: large)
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
    capture(app, name: "Job note keyboard \(large)")
    if app.buttons["keyboard-dismiss"].exists { app.buttons["keyboard-dismiss"].tap() }
    reveal(app.buttons["Save note"], in: app)
    app.buttons["Save note"].tap()
    XCTAssertTrue(app.buttons["open-note-editor"].waitForExistence(timeout: 10))
    try await archiveCurrentJob(app, large: large)
    try await restoreArchivedJob(app, large: large)
  }
  private func archiveCurrentJob(_ app: XCUIApplication, large: Bool) async throws {
    let options = app.buttons["header-options"]
    XCTAssertTrue(options.waitForExistence(timeout: 5))
    XCTAssertTrue(options.isHittable)
    XCTAssertGreaterThanOrEqual(options.frame.width, 44)
    XCTAssertGreaterThanOrEqual(options.frame.height, 44)
    XCTAssertFalse(app.buttons["Archive job"].exists)
    XCTAssertFalse(app.buttons["archive-job"].exists)
    capture(app, name: "Notebook with hidden archive \(large)")
    options.tap()
    let archive = app.buttons["Archive job"]
    XCTAssertTrue(archive.waitForExistence(timeout: 5))
    capture(app, name: "Job options menu \(large)")
    archive.tap()
    let confirm = app.alerts.buttons.matching(identifier: "confirm-job-archive").firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    capture(app, name: "Archive job confirmation \(large)")
    app.buttons["Cancel"].tap()
    XCTAssertTrue(options.waitForExistence(timeout: 5))
    XCTAssertFalse(archive.exists)
    options.tap()
    XCTAssertTrue(archive.waitForExistence(timeout: 5))
    archive.tap()
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.staticTexts["Hall and stairs"].exists)
    capture(app, name: "Active jobs after archive \(large)")
  }
  private func restoreArchivedJob(_ app: XCUIApplication, large: Bool) async throws {
    let confirm = app.alerts.buttons.matching(identifier: "confirm-job-archive").firstMatch
    openArchivedJobs(app, large: large)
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

  private func openArchivedJobs(_ app: XCUIApplication, large: Bool) {
    let options = app.buttons["jobs-options"]
    reveal(options, in: app)
    XCTAssertTrue(options.isHittable)
    XCTAssertGreaterThanOrEqual(options.frame.width, 44)
    XCTAssertGreaterThanOrEqual(options.frame.height, 44)
    XCTAssertFalse(app.buttons["Archived jobs"].exists)
    capture(app, name: "Home with hidden archived jobs \(large)")
    options.tap()
    let archived = app.buttons["Archived jobs"]
    XCTAssertTrue(archived.waitForExistence(timeout: 5))
    capture(app, name: "Jobs options menu \(large)")
    archived.tap()
  }
}
