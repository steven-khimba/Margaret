import XCTest

@MainActor extension MargaretUITests {
  func testFindActiveAndArchivedJobsAndClearSearch() async throws {
    try await searchJourney(large: false)
  }
  func testFindJobsWithAccessibilityText() async throws {
    try await searchJourney(large: true)
  }

  private func searchJourney(large: Bool) async throws {
    let app = XCUIApplication()
    if large {
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
      ]
    }
    try await signIn(app)
    addSearchJob(
      app, title: "Paint the hall", customer: "Sinead Murphy", site: "Dublin 2, D02 XR20")
    addSearchJob(
      app, title: "Repair the side gate", customer: "Conor Byrne", site: "Naas, W91 Y04D")
    capture(app, name: "All active jobs \(large)")
    verifyActiveSearch(app, large: large)
    verifyArchivedSearch(app, large: large)
  }

  private func verifyActiveSearch(_ app: XCUIApplication, large: Bool) {
    let active = "jobs-search"
    enterSearch(app, identifier: active, query: "SINEAD", large: large)
    XCTAssertTrue(app.staticTexts["Paint the hall"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["Repair the side gate"].exists)
    reveal(app.staticTexts["Paint the hall"], in: app)
    capture(app, name: "Customer search results \(large)")
    app.staticTexts["Paint the hall"].tap()
    XCTAssertTrue(app.buttons["header-options"].waitForExistence(timeout: 5))
    app.buttons["Back"].tap()
    XCTAssertEqual(app.textFields[active].value as? String, "SINEAD")
    clearSearch(app, identifier: active)
    enterSearch(app, identifier: active, query: "w91y04d", large: large)
    XCTAssertTrue(app.staticTexts["Repair the side gate"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["Paint the hall"].exists)
    capture(app, name: "Eircode search results \(large)")
    clearSearch(app, identifier: active)
    enterSearch(app, identifier: active, query: "unmatched work", large: large)
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "No matching jobs."))
        .firstMatch.waitForExistence(timeout: 5))
    capture(app, name: "No matching active jobs \(large)")
    clearSearch(app, identifier: active)
  }

  private func verifyArchivedSearch(_ app: XCUIApplication, large: Bool) {
    let active = "jobs-search"
    reveal(app.staticTexts["Paint the hall"], in: app)
    app.staticTexts["Paint the hall"].tap()
    app.buttons["header-options"].tap()
    app.buttons["Archive job"].tap()
    confirmSearchArchive(app)
    XCTAssertTrue(app.buttons["jobs-options"].waitForExistence(timeout: 10))
    app.buttons["jobs-options"].tap()
    app.buttons["Archived jobs"].tap()
    let archived = "archived-jobs-search"
    enterSearch(app, identifier: archived, query: "paint murphy", large: large)
    XCTAssertTrue(app.staticTexts["Paint the hall"].waitForExistence(timeout: 5))
    reveal(app.staticTexts["Paint the hall"], in: app)
    capture(app, name: "Archived search results \(large)")
    clearSearch(app, identifier: archived)
    enterSearch(app, identifier: archived, query: "gate", large: large)
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "No matching jobs."))
        .firstMatch.waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["Repair the side gate"].exists)
    capture(app, name: "No matching archived jobs \(large)")
    clearSearch(app, identifier: archived)
    reveal(app.staticTexts["Paint the hall"], in: app)
    app.staticTexts["Paint the hall"].tap()
    reveal(app.buttons["restore-job"], in: app)
    app.buttons["restore-job"].tap()
    confirmSearchArchive(app)
    XCTAssertTrue(
      app.staticTexts[
        "No archived jobs. Jobs you archive will stay here with their notes and documents."
      ].waitForExistence(timeout: 10))
    app.buttons["Back"].tap()
    enterSearch(app, identifier: active, query: "paint", large: large)
    XCTAssertTrue(app.staticTexts["Paint the hall"].waitForExistence(timeout: 5))
    clearSearch(app, identifier: active)
    XCTAssertTrue(app.staticTexts["Repair the side gate"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Paint the hall"].exists)
    capture(app, name: "Cleared search after restore \(large)")
  }

  private func confirmSearchArchive(_ app: XCUIApplication) {
    let confirm = app.alerts.buttons.matching(identifier: "confirm-job-archive").firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
  }

  private func addSearchJob(_ app: XCUIApplication, title: String, customer: String, site: String) {
    reveal(app.buttons["Add a job"], in: app)
    app.buttons["Add a job"].tap()
    app.textFields["job-customer"].tap()
    app.textFields["job-customer"].typeText(customer)
    let work = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(work, in: app)
    work.tap()
    work.typeText(title)
    let address = app.descendants(matching: .any).matching(identifier: "Site address (optional)")
      .firstMatch
    reveal(address, in: app)
    address.tap()
    address.typeText(site)
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    XCTAssertTrue(app.buttons["header-options"].waitForExistence(timeout: 10))
    app.buttons["Back"].tap()
    XCTAssertTrue(app.textFields["jobs-search"].waitForExistence(timeout: 5))
  }

  private func enterSearch(_ app: XCUIApplication, identifier: String, query: String, large: Bool) {
    let field = app.textFields[identifier]
    reveal(field, in: app)
    field.tap()
    field.typeText(query)
    capture(app, name: "\(identifier) keyboard \(query) \(large)")
    if query == "SINEAD" {
      field.typeText("\n")
      XCTAssertTrue(app.buttons["call-margaret"].waitForExistence(timeout: 5))
      capture(app, name: "Keyboard Search action dismissed \(large)")
    } else {
      reveal(app.buttons["keyboard-dismiss"], in: app)
      app.buttons["keyboard-dismiss"].tap()
    }
  }

  private func clearSearch(_ app: XCUIApplication, identifier: String) {
    let clear = app.buttons[identifier + "-clear"]
    reveal(clear, in: app)
    XCTAssertGreaterThanOrEqual(clear.frame.width, 44)
    XCTAssertGreaterThanOrEqual(clear.frame.height, 44)
    clear.tap()
    XCTAssertTrue(
      ["Job, customer or address", "Search"].contains(app.textFields[identifier].value as? String ?? ""))
    XCTAssertFalse(clear.exists)
  }
}
