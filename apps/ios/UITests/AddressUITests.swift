import XCTest

@MainActor extension MargaretUITests {
  func testJobAddressLookupFailureManualSaveAndMapsLink() async throws {
    try await addressJourney(largeText: false)
  }
  func testJobAddressWithAccessibilityText() async throws {
    try await addressJourney(largeText: true)
  }
  private func addressJourney(largeText: Bool) async throws {
    let app = XCUIApplication()
    if largeText {
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
      ]
    }
    try await signIn(app)
    app.buttons["Add a job"].tap()
    app.textFields["Who’s it for?"].tap()
    app.textFields["Who’s it for?"].typeText("Public venue")
    let title = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(title, in: app)
    title.tap()
    title.typeText("Paint gate")
    verifyInvalidEircode(app)
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    try await verifySavedAddress(app)
    verifySignOut(app)
  }

  private func verifyInvalidEircode(_ app: XCUIApplication) {
    let code = app.textFields["Eircode"]
    reveal(code, in: app)
    code.tap()
    code.typeText("invalid")
    capture(app, name: "New job Eircode keyboard")
    reveal(app.buttons["Look up address"], in: app)
    app.buttons["Look up address"].tap()
    XCTAssertTrue(
      app.staticTexts["Check the Eircode. It should have seven letters and numbers, like D02 XR20."]
        .waitForExistence(timeout: 5))
    capture(app, name: "Invalid Eircode with manual fallback")
  }

  private func verifySavedAddress(_ app: XCUIApplication) async throws {
    let code = app.textFields["Eircode"]
    expandCustomerAndAddress(app)
    XCTAssertTrue(app.buttons["job-address"].waitForExistence(timeout: 5))
    app.buttons["job-address"].tap()
    let save = app.buttons["Save address"]
    XCTAssertTrue(save.waitForExistence(timeout: 5))
    XCTAssertFalse(save.isEnabled)
    XCTAssertFalse(app.links["Open in Maps"].exists)
    capture(app, name: "Empty job address sheet")
    let field = app.descendants(matching: .any).matching(identifier: "Site address (optional)")
      .firstMatch
    reveal(field, in: app)
    field.tap()
    field.typeText("Leinster House, Kildare Street, Dublin 2, D02 XR20")
    reveal(app.buttons["keyboard-dismiss"], in: app)
    try await Task.sleep(for: .seconds(1))
    XCTAssertLessThanOrEqual(field.frame.maxY, app.scrollViews.firstMatch.frame.maxY + 1)
    capture(app, name: "Address editor keyboard")
    XCTAssertTrue(save.isHittable)
    app.buttons["keyboard-dismiss"].tap()
    XCTAssertEqual(code.value as? String, "D02 XR20")
    reveal(app.links["Open in Maps"], in: app)
    XCTAssertTrue(app.links["Open in Maps"].exists)
    XCTAssertGreaterThan(
      app.links["Open in Maps"].frame.width, app.scrollViews.firstMatch.frame.width * 0.8)
    capture(app, name: "Address editor with Maps directions")
    save.tap()
    XCTAssertTrue(app.buttons["job-address"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Leinster House, Kildare Street, Dublin 2, D02 XR20"].exists)
    app.buttons["job-address"].tap()
    XCTAssertTrue(code.waitForExistence(timeout: 5))
    XCTAssertEqual(code.value as? String, "D02 XR20")
    XCTAssertFalse(save.isEnabled)
    capture(app, name: "Persisted address and Eircode")
    reveal(app.links["Open in Maps"], in: app)
    try await verifyMapsDestination(app)
    app.activate()
    XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
    app.buttons["Close"].tap()
  }
  private func verifyMapsDestination(_ app: XCUIApplication) async throws {
    app.links["Open in Maps"].tap()
    let maps = XCUIApplication(bundleIdentifier: "com.apple.Maps")
    XCTAssertTrue(maps.wait(for: .runningForeground, timeout: 10))
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    if springboard.buttons["Allow Once"].waitForExistence(timeout: 3) {
      springboard.buttons["Allow Once"].tap()
    }
    if maps.buttons["Not Now"].waitForExistence(timeout: 3) { maps.buttons["Not Now"].tap() }
    // Reopen the destination after Maps' first-launch onboarding has completed.
    app.activate()
    reveal(app.links["Open in Maps"], in: app)
    app.links["Open in Maps"].tap()
    XCTAssertTrue(maps.wait(for: .runningForeground, timeout: 10))
    let destination = maps.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS[c] %@", "Leinster")
    ).firstMatch
    XCTAssertTrue(destination.waitForExistence(timeout: 15))
    try await Task.sleep(for: .seconds(1))
    capture(app, name: "Apple Maps directions destination")
  }

}
