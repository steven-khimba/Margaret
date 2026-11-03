import XCTest

@MainActor extension MargaretUITests {
  func testNoteAttachmentPickerPresentationAndSavedWriting() async throws {
    let app = XCUIApplication()
    try await signIn(app)
    app.buttons["Add a job"].tap()
    app.textFields["Who’s it for?"].tap()
    app.textFields["Who’s it for?"].typeText("Public venue")
    let title = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(title, in: app)
    title.tap()
    title.typeText("Gate photo attachment")
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    openNoteEditor(app)
    XCTAssertFalse(app.buttons["Note options"].exists)
    XCTAssertFalse(app.switches["Use for future suggestions"].exists)
    reveal(app.buttons["Choose photos"], in: app)
    capture(app, name: "Attachment note editor")
    app.buttons["Choose photos"].tap()
    XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 10))
    capture(app, name: "Note system photo picker")
    let tree = XCTAttachment(string: app.debugDescription)
    tree.name = "Photo picker accessibility"
    tree.lifetime = .keepAlways
    add(tree)
    app.buttons["Cancel"].tap()
    reveal(app.buttons["Attach files"], in: app)
    app.buttons["Attach files"].tap()
    XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 10))
    capture(app, name: "Note system file picker")
    app.buttons["Cancel"].tap()
    let editor = app.textViews["Site note"]
    reveal(editor, in: app)
    editor.tap()
    editor.typeText("Side gate is 90 cm wide.")
    capture(app, name: "Attachment editor keyboard")
    reveal(app.buttons["Save note"], in: app)
    app.buttons["Save note"].tap()
    XCTAssertTrue(app.staticTexts["Side gate is 90 cm wide."].waitForExistence(timeout: 10))
    capture(app, name: "Saved writing after picker cancellation")
    verifySignOut(app)
  }
  func testSelectedPhotoSavesWithoutTextAndReopensAfterRestart() async throws {
    print("Native attachment fixture endpoint: \(testBase)")
    let app = XCUIApplication()
    if ProcessInfo.processInfo.environment["MARGARET_NATIVE_LARGE_TEXT"] == "1" {
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
      ]
    }
    try await signIn(app)
    createPhotoJob(app)
    openNoteEditor(app)
    reveal(app.buttons["Choose photos"], in: app)
    app.buttons["Choose photos"].tap()
    selectNotePhoto(app)
    let save = app.buttons["Save note"]
    let enabled = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "enabled == true"), object: save)
    await fulfillment(of: [enabled], timeout: 15)
    let attachment = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Photo-"))
      .firstMatch
    XCTAssertTrue(attachment.waitForExistence(timeout: 10))
    let name = attachment.label
    capture(app, name: "Photo-only draft ready to save")
    app.buttons["Close"].tap()
    XCTAssertTrue(app.buttons["Continue note"].waitForExistence(timeout: 10))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["resume-job"].waitForExistence(timeout: 10))
    app.buttons["resume-job"].tap()
    openNoteEditor(app)
    XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10))
    capture(app, name: "Photo draft retained after restart")
    reveal(save, in: app)
    save.tap()
    XCTAssertTrue(app.buttons["save-note"].waitForNonExistence(timeout: 10))
    XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10))
    capture(app, name: "Saved photo-only notebook")
    reveal(app.buttons[name], in: app)
    app.buttons[name].tap()
    try await Task.sleep(for: .seconds(5))
    capture(app, name: "Saved note photo preview")
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["resume-job"].waitForExistence(timeout: 10))
    app.buttons["resume-job"].tap()
    XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10))
    capture(app, name: "Photo attachment retained after restart")
    verifySignOut(app)
  }

  private func selectNotePhoto(_ app: XCUIApplication) {
    let asset = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
    let library = app.scrollViews["photosView_content_scroll_view"]
    XCTAssertTrue(library.waitForExistence(timeout: 15))
    let onboardingClose = library.buttons["Close"].firstMatch
    if onboardingClose.exists && onboardingClose.isHittable { onboardingClose.tap() }
    for _ in 0..<6 {
      if asset.exists && asset.isHittable { break }
      library.swipeUp()
    }
    XCTAssertTrue(asset.exists && asset.isHittable)
    capture(app, name: "Loaded note photo library")
    let tree = XCTAttachment(string: app.debugDescription)
    tree.name = "Loaded photo picker accessibility"
    tree.lifetime = .keepAlways
    add(tree)
    asset.tap()
    capture(app, name: "Photo selection returned to editor")
    let selectionTree = XCTAttachment(string: app.debugDescription)
    selectionTree.name = "After photo selection accessibility"
    selectionTree.lifetime = .keepAlways
    add(selectionTree)
  }
  private func createPhotoJob(_ app: XCUIApplication) {
    app.buttons["Add a job"].tap()
    app.textFields["Who’s it for?"].tap()
    app.textFields["Who’s it for?"].typeText("Public venue")
    let title = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(title, in: app)
    title.tap()
    title.typeText("Photo-only site record")
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
  }
}
