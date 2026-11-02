import XCTest

@MainActor extension MargaretUITests {
  func testLateNoteSavePreservesNewDraftAcrossNavigation() async throws {
    let app = XCUIApplication()
    try await signIn(app)
    verifyEnquiryRecovery(app)
    openNoteEditor(app)
    let editor = app.textViews["Site note"]
    reveal(editor, in: app)
    editor.tap()
    editor.typeText("First saved note")
    struct Empty: Decodable {}
    let _: Empty = try await fixtureRequest("test/hold-next-note", body: [:])
    reveal(app.buttons["Save note"], in: app)
    let editorBeforeSave = editor.frame
    let actionBeforeSave = app.buttons["save-note"].frame
    app.buttons["Save note"].tap()
    try await waitForPendingNote()
    XCTAssertEqual(editor.frame, editorBeforeSave)
    XCTAssertEqual(app.buttons["save-note"].frame, actionBeforeSave)
    app.buttons["Close"].tap()
    app.buttons["Back"].tap()
    XCTAssertTrue(app.buttons["resume-job"].waitForExistence(timeout: 5))
    let _: Empty = try await fixtureRequest("test/hold-next-detail", body: [:])
    app.buttons["resume-job"].tap()
    openNoteEditor(app)
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    reveal(editor, in: app)
    editor.tap()
    editor.typeText(" New writing")
    let expected = try XCTUnwrap(editor.value as? String)
    reveal(app.buttons["Saving…"], in: app)
    XCTAssertFalse(app.buttons["Saving…"].isEnabled)
    let frames = (editor: editor.frame, action: app.buttons["save-note"].frame)
    capture(app, name: "New editor while old save is pending")
    let _: Empty = try await fixtureRequest("test/release-detail", body: [:])
    let _: Empty = try await fixtureRequest("test/release-note", body: [:])
    XCTAssertTrue(app.buttons["Save note"].waitForExistence(timeout: 5))
    XCTAssertEqual(editor.frame, frames.editor)
    XCTAssertEqual(app.buttons["save-note"].frame, frames.action)
    XCTAssertEqual(editor.value as? String, expected)
    capture(app, name: "New writing survives delayed save")
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["resume-job"].waitForExistence(timeout: 10))
    app.buttons["resume-job"].tap()
    openNoteEditor(app)
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    XCTAssertEqual(editor.value as? String, expected)
    app.buttons["Close"].tap()
    XCTAssertTrue(app.staticTexts["First saved note"].waitForExistence(timeout: 5))
    capture(app, name: "Notebook has late saved note and unfinished draft")
    verifySignOut(app)
  }

  private func waitForPendingNote() async throws {
    struct Pending: Decodable { let pending: Bool }
    for _ in 0..<50 {
      let state: Pending = try await fixtureRequest("test/note-pending")
      if state.pending { return }
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTFail("Note save did not reach the held response")
  }

}

@MainActor extension MargaretUITests {
  func verifyNoteRecovery(_ app: XCUIApplication) async throws {
    openNoteEditor(app)
    let editor = app.textViews["Site note"]
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    reveal(editor, in: app)
    editor.tap()
    let note = "Prepare walls and apply two coats."
    editor.typeText(note)
    capture(app, name: "Note keyboard")
    reveal(app.buttons["keyboard-dismiss"], in: app)
    app.buttons["keyboard-dismiss"].tap()
    verifyNoteOptions(app)
    var fail = URLRequest(
      url: try XCTUnwrap(URL(string: testBase + "/test/fail-next-note")))
    fail.httpMethod = "POST"
    let (_, response) = try await URLSession.shared.data(for: fail)
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    reveal(app.buttons["Save note"], in: app)
    app.buttons["Save note"].tap()
    XCTAssertTrue(app.buttons["Check saved notes"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Check saved notes"].isHittable)
    XCTAssertEqual(editor.value as? String, note)
    capture(app, name: "Note kept after connection failure")
    reveal(app.buttons["Check saved notes"], in: app)
    app.buttons["Check saved notes"].tap()
    XCTAssertTrue(app.buttons["Continue note"].waitForExistence(timeout: 5))
    XCTAssertFalse(editor.exists)
    capture(app, name: "Notebook after uncertain save")
    verifyRestoredNote(app, note: note)
  }

  private func verifyNoteOptions(_ app: XCUIApplication) {
    reveal(app.buttons["Note options"], in: app)
    app.buttons["Note options"].tap()
    app.scrollViews.firstMatch.swipeUp()
    let learning = app.switches["Use for future suggestions"]
    reveal(learning, in: app)
    // Tap the visible thumb after scrolling the expanded options into view.
    learning.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    XCTAssertEqual(learning.value as? String, "0")
    capture(app, name: "Note options with learning excluded")
    app.buttons["Close"].tap()
    XCTAssertFalse(app.textViews["Site note"].exists)
    XCTAssertFalse(app.switches["Use for future suggestions"].exists)
    capture(app, name: "Notebook keeps note options in its editor")
    openNoteEditor(app)
    reveal(app.buttons["Note options"], in: app)
    app.buttons["Note options"].tap()
    app.scrollViews.firstMatch.swipeUp()
    reveal(learning, in: app)
    XCTAssertEqual(learning.value as? String, "0")
  }

  private func verifyRestoredNote(_ app: XCUIApplication, note: String) {
    let editor = app.textViews["Site note"]
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["resume-job"].waitForExistence(timeout: 10))
    capture(app, name: "Pick up where you left off")
    app.buttons["resume-job"].tap()
    openNoteEditor(app)
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    XCTAssertEqual(editor.value as? String, note)
    reveal(app.buttons["Note options"], in: app)
    app.buttons["Note options"].tap()
    let learning = app.switches["Use for future suggestions"]
    reveal(learning, in: app)
    XCTAssertEqual(learning.value as? String, "0")
    capture(app, name: "Restored note retains learning exclusion")
    reveal(app.buttons["Clear draft"], in: app)
    app.buttons["Clear draft"].tap()
    XCTAssertTrue(app.buttons["Undo"].exists)
    capture(app, name: "Cleared note with undo")
    reveal(app.buttons["Undo"], in: app)
    app.buttons["Undo"].tap()
    XCTAssertEqual(editor.value as? String, note)
    reveal(learning, in: app)
    XCTAssertEqual(learning.value as? String, "0")
    reveal(app.buttons["Save note"], in: app)
    app.buttons["Save note"].tap()
    XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["Saved to this job"].exists)
    capture(app, name: "Saved note")
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["resume-job"].waitForExistence(timeout: 10))
    app.buttons["resume-job"].tap()
    XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
    XCTAssertFalse(editor.exists)
    XCTAssertFalse(app.staticTexts["Enquiry"].exists)
    capture(app, name: "Restored notebook without status tag")
    openNoteEditor(app)
    XCTAssertEqual(editor.value as? String, "")
    XCTAssertFalse(app.buttons["Save note"].isEnabled)
    capture(app, name: "Empty note editor")
    app.buttons["Close"].tap()
  }

}

@MainActor extension MargaretUITests {
  func testFailedNoteSaveBringsRecoveryIntoView() async throws {
    try await verifyVisibleSaveError(largeText: false)
  }

  func testFailedNoteSaveBringsRecoveryIntoViewWithLargeText() async throws {
    try await verifyVisibleSaveError(largeText: true)
  }

  private func verifyVisibleSaveError(largeText: Bool) async throws {
    let app = XCUIApplication()
    if largeText {
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
      ]
    }
    try await signIn(app)
    app.buttons["Add a job"].tap()
    app.textFields["Who’s it for?"].tap()
    app.textFields["Who’s it for?"].typeText("Niamh Byrne")
    let title = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(title, in: app)
    title.tap()
    title.typeText("Patio repair")
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    openNoteEditor(app)
    let editor = app.textViews["Site note"]
    editor.tap()
    editor.typeText("Bring the narrow wheelbarrow.")
    reveal(app.buttons["keyboard-dismiss"], in: app)
    app.buttons["keyboard-dismiss"].tap()
    verifyNoteOptions(app)
    struct Empty: Decodable {}
    let _: Empty = try await fixtureRequest("test/fail-next-note", body: [:])
    app.buttons["Save note"].tap()
    let recovery = app.buttons["Check saved notes"]
    XCTAssertTrue(recovery.waitForExistence(timeout: 5))
    XCTAssertTrue(recovery.isHittable)
    let page = app.scrollViews.firstMatch.frame
    XCTAssertGreaterThanOrEqual(recovery.frame.minY, page.minY)
    XCTAssertLessThanOrEqual(recovery.frame.maxY, page.maxY)
    XCTAssertEqual(editor.value as? String, "Bring the narrow wheelbarrow.")
    capture(app, name: "Failed save recovery is visible without scrolling")
    recovery.tap()
    XCTAssertTrue(app.buttons["Continue note"].waitForExistence(timeout: 5))
  }
}
