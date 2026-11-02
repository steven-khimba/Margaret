import XCTest

@MainActor extension MargaretUITests {
  func testRemoteRelinkBlocksRestoredDraftAndRetainsHistoricalConversation() async throws {
    try await runRelinkJourney(largeText: false)
  }
  func testRemoteRelinkWithAccessibilityText() async throws {
    try await runRelinkJourney(largeText: true)
  }
  private func runRelinkJourney(largeText: Bool) async throws {
    let app = XCUIApplication()
    if largeText {
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
      ]
    }
    try await signIn(app)
    let title = "Isolated work \(UUID().uuidString.prefix(6))"
    createIsolatedDraft(app, title: title)
    try await relinkAndReview(app, title: title)
    try await reviewOriginalHistory(app)
  }
  private func createIsolatedDraft(_ app: XCUIApplication, title: String) {
    let add =
      app.buttons["Add a job"].exists
      ? app.buttons["Add a job"] : app.buttons["Continue your draft"]
    add.tap()
    app.textFields["Who’s it for?"].tap()
    app.textFields["Who’s it for?"].typeText("Original customer")
    let work = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(work, in: app)
    work.tap()
    work.typeText(title)
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    XCTAssertTrue(app.staticTexts["Job"].waitForExistence(timeout: 10))
    openNoteEditor(app)
    let editor = app.textViews["Site note"]
    reveal(editor, in: app)
    editor.tap()
    editor.typeText("Original customer’s unfinished writing")
  }
  private func relinkAndReview(_ app: XCUIApplication, title: String) async throws {
    app.terminate()
    struct Relink: Encodable { let title: String }
    var request = URLRequest(url: try XCTUnwrap(URL(string: testBase + "/test/relink-job")))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(Relink(title: title))
    let (_, response) = try await URLSession.shared.data(for: request)
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    app.launch()
    XCTAssertTrue(app.buttons["resume-job"].waitForExistence(timeout: 10))
    app.buttons["resume-job"].tap()
    openNoteEditor(app)
    let warning = app.staticTexts.matching(
      NSPredicate(
        format: "label BEGINSWITH %@", "This draft belongs to an earlier customer context.")
    ).firstMatch
    reveal(warning, in: app)
    XCTAssertTrue(warning.exists)
    XCTAssertFalse(app.buttons["Save note"].isEnabled)
    capture(app, name: "Restored draft blocked after remote customer relink")
    reveal(app.buttons["Clear draft"], in: app)
    app.buttons["Clear draft"].tap()
    app.buttons["Close"].tap()
    app.buttons["Back"].tap()
  }
  private func reviewOriginalHistory(_ app: XCUIApplication) async throws {
    app.buttons["Settings"].tap()
    reveal(app.buttons["What Margaret remembers"], in: app)
    app.buttons["What Margaret remembers"].tap()
    app.buttons["Working with"].tap()
    let original = app.buttons.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Original customer ·")
    ).firstMatch
    XCTAssertTrue(original.waitForExistence(timeout: 5))
    original.tap()
    reveal(app.buttons["Conversations and drafts"], in: app)
    app.buttons["Conversations and drafts"].tap()
    app.buttons["Conversation"].tap()
    let historical = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", " · historical"))
      .firstMatch
    XCTAssertTrue(historical.waitForExistence(timeout: 5))
    historical.tap()
    XCTAssertTrue(app.staticTexts["Original customer site discussion"].waitForExistence(timeout: 5))
    let notice = app.staticTexts[
      "Historical conversation · read-only. Choose New conversation to continue."]
    reveal(notice, in: app)
    XCTAssertTrue(notice.exists)
    XCTAssertFalse(app.buttons["Ask Margaret"].isEnabled)
    capture(app, name: "Original customer historical conversation read-only")
    reveal(app.buttons["Delete conversation"], in: app)
    app.buttons["Delete conversation"].tap()
    XCTAssertFalse(app.staticTexts["Original customer site discussion"].exists)
  }
}
