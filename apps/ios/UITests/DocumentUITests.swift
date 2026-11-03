import XCTest

@MainActor extension MargaretUITests {
  func testDocumentSaveShowsValidationBesideAction() async throws {
    let app = XCUIApplication()
    try await signIn(app)
    verifyEnquiryRecovery(app)
    openDocuments(app)
    XCTAssertTrue(app.buttons["New document"].waitForExistence(timeout: 10))
    app.buttons["New document"].tap()
    chooseDocumentJob(app)
    XCTAssertTrue(app.buttons["Save draft"].waitForExistence(timeout: 5))
    capture(app, name: "New document before save")
    app.buttons["Save draft"].tap()
    let error = app.staticTexts[
      "Fill in each line’s description, quantity and price."]
    XCTAssertTrue(error.waitForExistence(timeout: 5))
    capture(app, name: "Save draft validation at original scroll position")
    XCTAssertTrue(error.isHittable, "Save must explain missing details without requiring a scroll")
  }

  func testInvoiceDraftSaveRetryAndActualPDF() async throws {
    try await invoiceJourney(large: false)
  }

  func testInvoiceDraftSaveRetryAndActualPDFWithDarkAccessibilityText() async throws {
    try await invoiceJourney(large: true)
  }

  private func openDocuments(_ app: XCUIApplication) {
    app.buttons["Back"].tap()
    let options = app.buttons["jobs-options"]
    reveal(options, in: app)
    XCTAssertFalse(app.buttons["Documents"].exists)
    capture(app, name: "Home with Documents in options")
    options.tap()
    XCTAssertTrue(app.buttons["Documents"].waitForExistence(timeout: 5))
    capture(app, name: "Jobs options with Documents")
    app.buttons["Documents"].tap()
  }

  private func chooseDocumentJob(_ app: XCUIApplication) {
    let job = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Hall and stairs")).firstMatch
    XCTAssertTrue(job.waitForExistence(timeout: 5))
    job.tap()
  }

  private func invoiceJourney(large: Bool) async throws {
    let app = XCUIApplication()
    if large {
      app.launchArguments += [
        "-AppleInterfaceStyle", "Dark",
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
      ]
    }
    try await signIn(app)
    verifyEnquiryRecovery(app)
    openDocuments(app)
    XCTAssertTrue(app.buttons["New document"].waitForExistence(timeout: 10))
    app.buttons["New document"].tap()
    chooseDocumentJob(app)
    XCTAssertTrue(app.buttons["Save draft"].waitForExistence(timeout: 5))
    app.buttons["Save draft"].tap()
    let feedback = app.staticTexts["Fill in each line’s description, quantity and price."]
    XCTAssertTrue(feedback.waitForExistence(timeout: 5))
    XCTAssertTrue(feedback.isHittable)
    capture(app, name: "Visible document validation \(large ? "large" : "regular")")
    let type = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Estimate")).firstMatch
    revealDocumentField(type, app: app)
    type.tap()
    app.buttons["Invoice"].tap()
    fillDocumentField("Description", value: "Garden work", app: app)
    fillDocumentField("0.00", value: "75.10", app: app)
    capture(app, name: "Document price keyboard \(large ? "large" : "regular")")
    if app.buttons["keyboard-dismiss"].isHittable { app.buttons["keyboard-dismiss"].tap() }
    struct Empty: Decodable {}
    let _: Empty = try await fixtureRequest("test/lose-next-document-reply", body: [:])
    app.buttons["Save draft"].tap()
    XCTAssertTrue(app.buttons["Retry save"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["The save could not be confirmed."].isHittable)
    capture(app, name: "Uncertain document save \(large ? "large" : "regular")")
    app.buttons["Retry save"].tap()
    try await verifySavedInvoicePDF(app, large: large)
  }

  private func verifySavedInvoicePDF(_ app: XCUIApplication, large: Bool) async throws {
    let pdf = app.buttons["document-view-pdf"]
    XCTAssertTrue(pdf.waitForExistence(timeout: 10))
    XCTAssertTrue(
      pdf.isHittable, "Actual PDF must be reachable without scrolling through the summary")
    XCTAssertFalse(app.buttons["Approve document"].isEnabled)
    capture(app, name: "Saved invoice with PDF action \(large ? "large" : "regular")")
    struct Attempt: Decodable {
      let operation: String
      let documentId: String
    }
    let attempts: [Attempt] = try await fixtureRequest("test/document-save-attempts")
    XCTAssertEqual(attempts.count, 2)
    XCTAssertEqual(
      Set(attempts.map(\.operation)).count, 1, "An uncertain retry must keep its operation")
    XCTAssertEqual(
      Set(attempts.map(\.documentId)).count, 1, "Retry must not create a duplicate invoice")
    pdf.tap()
    XCTAssertTrue(app.staticTexts["PDF preview"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["Export PDF"].isHittable)
    XCTAssertTrue(
      app.descendants(matching: .any).matching(identifier: "document-pdf-view").firstMatch.exists)
    capture(app, name: "Actual saved invoice PDF \(large ? "large" : "regular")")
    app.buttons["Close"].tap()
    XCTAssertTrue(pdf.waitForExistence(timeout: 5))
    app.buttons["Back"].tap()
    XCTAssertTrue(app.buttons["New document"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.staticTexts.matching(identifier: "Invoice").count, 1)
    capture(app, name: "One persisted invoice after retry \(large ? "large" : "regular")")
  }

  private func fillDocumentField(_ label: String, value: String, app: XCUIApplication) {
    let field = app.descendants(matching: .any).matching(identifier: label).matching(
      NSPredicate(
        format: "elementType == %d OR elementType == %d",
        XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue)
    ).firstMatch
    revealDocumentField(field, app: app)
    XCTAssertTrue(field.isHittable)
    field.tap()
    field.typeText(value)
    XCTAssertFalse(app.staticTexts["Fill in each line’s description, quantity and price."].exists)
    let entered = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "(elementType == %d OR elementType == %d) AND value == %@",
        XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue,
        value)
    ).firstMatch
    XCTAssertTrue(entered.isHittable, "The active field must stay visible above the keyboard")
  }

  private func revealDocumentField(_ field: XCUIElement, app: XCUIApplication) {
    if app.keyboards.firstMatch.exists && app.buttons["keyboard-dismiss"].isHittable {
      app.buttons["keyboard-dismiss"].tap()
    }
    let scroll = app.scrollViews.firstMatch
    for _ in 0..<64 {
      let frame = scroll.frame
      let top = frame.minY + 12
      let bottom = frame.maxY - 20
      if field.exists && field.isHittable { return }
      let origin = app.coordinate(withNormalizedOffset: .zero)
      let start = bottom - 20
      let end = max(top + 20, start - 120)
      origin.withOffset(CGVector(dx: frame.minX + 12, dy: start)).press(
        forDuration: 0.05,
        thenDragTo: origin.withOffset(CGVector(dx: frame.minX + 12, dy: end)))
    }
    XCTFail("Document field must be fully visible before editing")
  }
}
