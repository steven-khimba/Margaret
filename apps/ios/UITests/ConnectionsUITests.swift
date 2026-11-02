import XCTest

@MainActor extension MargaretUITests {
  func testDisconnectGmailConfirmationAndSavedStatus() async throws {
    try await disconnectJourney(darkLarge: false)
  }
  func testDisconnectGmailWithDarkAccessibilityText() async throws {
    try await disconnectJourney(darkLarge: true)
  }
  private func disconnectJourney(darkLarge: Bool) async throws {
    let app = XCUIApplication()
    if darkLarge {
      app.launchArguments += ["-AppleInterfaceStyle", "Dark", "-UIPreferredContentSizeCategoryName",
                              "UICTContentSizeCategoryAccessibilityXXXL"]
    }
    try await signIn(app)
    var request = URLRequest(url: try XCTUnwrap(URL(string: testBase + "/test/gmail-connection")))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(["business": "Kearney Painting"])
    let (_, response) = try await URLSession.shared.data(for: request)
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    app.buttons["Settings"].tap()
    reveal(app.buttons["Connections"], in: app)
    app.buttons["Connections"].tap()
    XCTAssertTrue(app.staticTexts["garden@example.test"].waitForExistence(timeout: 5))
    capture(app, name: "Connected mailbox \(darkLarge ? "dark large" : "light")")
    let confirm = app.buttons["confirm-gmail-disconnect"]
    let disconnect = app.scrollViews["gmail-connection-content"].buttons["Disconnect Gmail"]
    revealMailbox(disconnect, in: app, until: confirm)
    if !confirm.exists { disconnect.tap() }
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    capture(app, name: "Actual disconnect sheet \(darkLarge ? "dark large" : "light")")
    XCTAssertTrue(app.buttons["Keep connected"].isHittable)
    app.buttons["Keep connected"].tap()
    XCTAssertTrue(disconnect.waitForExistence(timeout: 5))
    revealMailbox(disconnect, in: app, until: confirm)
    if !confirm.exists { disconnect.tap() }
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    revealMailbox(app.staticTexts["Not connected"], in: app)
    XCTAssertTrue(app.staticTexts["Not connected"].waitForExistence(timeout: 5))
    XCTAssertFalse(disconnect.exists)
    capture(app, name: "Disconnected mailbox \(darkLarge ? "dark large" : "light")")
  }
  private func revealMailbox(
    _ element: XCUIElement, in app: XCUIApplication, until destination: XCUIElement? = nil
  ) {
    let scroll = app.scrollViews["gmail-connection-content"]
    XCTAssertTrue(scroll.exists)
    let footer = app.buttons.matching(
      NSPredicate(format: "label IN %@", ["Connect Gmail", "Reconnect Gmail", "Check connection"])
    ).firstMatch
    for _ in 0..<24 {
      // XCTest may activate the revealed button as a scrolling gesture ends.
      // Stop as soon as its destination appears; never gesture through that sheet.
      if destination?.exists == true { return }
      let top = scroll.frame.minY + 12
      let bottom = min(scroll.frame.maxY, footer.frame.minY - 20)
      if element.exists && element.isHittable
        && element.frame.minY >= top && element.frame.maxY <= bottom { return }
      // The parent Settings sheet remains in the accessibility tree. Drag only
      // this page, above the fixed footer: XCTest can call covered controls hittable.
      let origin = app.coordinate(withNormalizedOffset: .zero)
      let distance = min(150, max(30, abs(element.frame.midY - (top + bottom) / 2)))
      let downward = element.exists && element.frame.minY < top
      let startY = downward ? top + 30 : bottom - 30
      let endY = startY + (downward ? distance : -distance)
      // Use the page margin so a slow drag never begins on a button or selectable email.
      let dragX = scroll.frame.maxX - 12
      let start = origin.withOffset(CGVector(dx: dragX, dy: startY))
      let end = origin.withOffset(CGVector(dx: dragX, dy: endY))
      start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }
    capture(app, name: "Mailbox control unreachable")
    XCTFail("Mailbox control did not become fully visible above the fixed action")
  }

  func testSettingsOpensConnectionsAndExplainsUnavailableGmail() async throws {
    let app = XCUIApplication()
    try await signIn(app)
    capture(app, name: "Home with Settings")
    app.buttons["Settings"].tap()
    let connections = app.buttons["Connections"]
    reveal(connections, in: app)
    XCTAssertTrue(connections.exists)
    capture(app, name: "Settings connections entry")
    connections.tap()
    let unavailable = app.staticTexts["Gmail connections aren’t available on this server yet."]
    XCTAssertTrue(unavailable.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Not connected"].exists)
    XCTAssertFalse(app.buttons["Connect Gmail"].isEnabled)
    capture(app, name: "Gmail configuration unavailable")
    app.buttons["Back"].tap()
    XCTAssertTrue(app.buttons["Connections"].waitForExistence(timeout: 5))
    reveal(app.buttons["Business and bank details"], in: app)
    app.buttons["Business and bank details"].tap()
    XCTAssertTrue(app.textFields["Legal business name"].waitForExistence(timeout: 5))
    capture(app, name: "Business details opened from Settings")
    app.buttons["Back"].tap()
    reveal(app.buttons["Your PDF style"], in: app)
    app.buttons["Your PDF style"].tap()
    XCTAssertTrue(app.buttons["Use this style"].waitForExistence(timeout: 5))
    capture(app, name: "PDF style opened from Settings")
    app.buttons["Back"].tap()
    app.buttons["Close"].tap()
    XCTAssertTrue(app.buttons["call-margaret"].waitForExistence(timeout: 5))
  }
}
