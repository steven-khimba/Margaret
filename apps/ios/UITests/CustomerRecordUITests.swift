import XCTest

@MainActor extension MargaretUITests {
  func testCustomerRecordReadOnlyContactEditAndDirections() async throws {
    try await customerJourney(large: false)
  }
  func testCustomerRecordWithDarkAccessibilityText() async throws {
    try await customerJourney(large: true)
  }
  private func customerJourney(large: Bool) async throws {
    let app = XCUIApplication()
    if large {
      app.launchArguments += ["-AppleInterfaceStyle", "Dark",
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    }
    try await signIn(app)
    app.buttons["Add a job"].tap()
    app.textFields["Who’s it for?"].tap()
    app.textFields["Who’s it for?"].typeText("Mary Fixture")
    let title = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(title, in: app)
    title.tap()
    title.typeText("Three large oak trees")
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    verifyCustomerDisclosure(app)
    let customer = app.buttons["job-customer"]
    XCTAssertTrue(customer.waitForExistence(timeout: 5))
    customer.tap()
    XCTAssertTrue(app.staticTexts["No phone number saved"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.textFields.count, 0)
    XCTAssertFalse(app.buttons["Confirm customer link"].exists)
    XCTAssertFalse(app.buttons["Call customer"].isEnabled)
    XCTAssertFalse(app.buttons["WhatsApp customer"].isEnabled)
    capture(app, name: "Read only customer with missing contact details")
    reveal(app.buttons["Update customer details"], in: app)
    app.buttons["Update customer details"].tap()
    let save = app.buttons["Save customer details"]
    XCTAssertTrue(save.waitForExistence(timeout: 5))
    XCTAssertFalse(save.isEnabled)
    try await editCustomerContacts(app, save: save)
    XCTAssertTrue(app.staticTexts["Customer record"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Call customer"].isEnabled)
    XCTAssertTrue(app.buttons["WhatsApp customer"].isEnabled)
    let directions = app.buttons["Directions"]
    reveal(directions, in: app)
    XCTAssertTrue(directions.isEnabled)
    XCTAssertEqual(app.textFields.count, 0)
    capture(app, name: "Read only customer with saved contact actions")
    if !large { try await verifyCustomerDirections(app) }
    app.buttons["Close"].tap()
    XCTAssertTrue(customer.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["job-address"].label.contains("Add an address"))
    verifyWeatherCreditsInSettings(app)
  }
  private func verifyWeatherCreditsInSettings(_ app: XCUIApplication) {
    app.buttons["Back"].tap()
    XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.links["MET Norway · CC BY 4.0"].exists)
    app.buttons["Settings"].tap()
    let credit = app.links["MET Norway · CC BY 4.0"]
    reveal(credit, in: app)
    XCTAssertTrue(credit.isHittable)
    XCTAssertTrue(app.links["Meteocons"].exists)
    capture(app, name: "Weather credits in Settings")
  }
  private func verifyCustomerDisclosure(_ app: XCUIApplication) {
    let disclosure = app.buttons["job-customer-disclosure"]
    XCTAssertTrue(disclosure.waitForExistence(timeout: 5))
    XCTAssertEqual(disclosure.value as? String, "Collapsed")
    XCTAssertFalse(app.buttons["job-customer"].exists)
    XCTAssertFalse(app.buttons["job-address"].exists)
    XCTAssertTrue(app.buttons["job-schedule"].exists)
    XCTAssertFalse(app.links["MET Norway · CC BY 4.0"].exists)
    capture(app, name: "Customer and address collapsed")
    expandCustomerAndAddress(app)
    XCTAssertTrue(app.buttons["job-customer"].exists)
    XCTAssertTrue(app.buttons["job-address"].exists)
    capture(app, name: "Customer and address expanded together")
    reveal(disclosure, in: app)
    disclosure.tap()
    XCTAssertFalse(app.buttons["job-customer"].exists)
    XCTAssertFalse(app.buttons["job-address"].exists)
    expandCustomerAndAddress(app)
  }
  private func editCustomerContacts(_ app: XCUIApplication, save: XCUIElement) async throws {
    let phone = app.textFields["customer-phone"]
    reveal(phone, in: app)
    phone.tap()
    phone.typeText("+447700900123")
    capture(app, name: "Customer phone keyboard")
    reveal(app.buttons["keyboard-dismiss"], in: app)
    app.buttons["keyboard-dismiss"].tap()
    let address = app.descendants(matching: .any).matching(identifier: "customer-address").firstMatch
    reveal(address, in: app)
    address.tap()
    address.typeText("Leinster House, Kildare Street, Dublin 2, D02 XR20")
    try await Task.sleep(for: .milliseconds(600))
    let editorScroll = app.scrollViews.containing(.any, identifier: "customer-address").firstMatch
    XCTAssertLessThanOrEqual(address.frame.maxY, editorScroll.frame.maxY + 1)
    capture(app, name: "Customer address keyboard")
    reveal(app.buttons["keyboard-dismiss"], in: app)
    app.buttons["keyboard-dismiss"].tap()
    reveal(save, in: app)
    save.tap()
  }
  private func verifyCustomerDirections(_ app: XCUIApplication) async throws {
    app.buttons["Directions"].tap()
    let maps = XCUIApplication(bundleIdentifier: "com.apple.Maps")
    XCTAssertTrue(maps.wait(for: .runningForeground, timeout: 10))
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    if springboard.buttons["Allow Once"].waitForExistence(timeout: 3) {
      springboard.buttons["Allow Once"].tap()
    }
    if maps.buttons["Not Now"].waitForExistence(timeout: 3) { maps.buttons["Not Now"].tap() }
    app.activate()
    reveal(app.buttons["Directions"], in: app)
    app.buttons["Directions"].tap()
    XCTAssertTrue(maps.wait(for: .runningForeground, timeout: 10))
    let destination = maps.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS[c] %@", "Leinster")
    ).firstMatch
    XCTAssertTrue(destination.waitForExistence(timeout: 15))
    try await Task.sleep(for: .milliseconds(500))
    capture(app, name: "Default navigation app showing saved customer destination")
    app.activate()
    XCTAssertTrue(app.staticTexts["Customer record"].waitForExistence(timeout: 5))
  }
}
