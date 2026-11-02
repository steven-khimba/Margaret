import XCTest

@MainActor extension MargaretUITests {
  func finishCallingSetup(_ app: XCUIApplication, expectCamera: Bool = false) {
    let next = app.buttons["calling-setup-continue"]
    guard next.waitForExistence(timeout: 2) else { return }
    var cameraSeen = false
    for _ in 0..<3 {
      guard next.exists else { return }
      capture(app, name: "Permission setup")
      cameraSeen = cameraSeen || app.staticTexts["A clearer picture.\nA better quote."].exists
      let done = next.label == "Continue to Margaret"
      if done && expectCamera {
        XCTAssertTrue(cameraSeen)
        XCTAssertTrue(app.staticTexts["You’re ready."].exists)
      }
      next.tap()
      if done { return }
      let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
      let alert = springboard.alerts.firstMatch
      if alert.waitForExistence(timeout: 5) {
        capture(app, name: "System permission")
        if alert.buttons["Allow"].exists {
          alert.buttons["Allow"].tap()
        } else if alert.buttons["OK"].exists {
          alert.buttons["OK"].tap()
        }
      }
      XCTAssertTrue(next.waitForExistence(timeout: 5))
    }
  }

  func testSignInPreparesCameraAndMicrophoneAndCallHasNoSetupScreen() async throws {
    let app = XCUIApplication()
    try await signIn(app, prepareCalling: false, resetCallingSetup: true)
    let setup = app.buttons["calling-setup-continue"]
    XCTAssertTrue(setup.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["A little setup.\nThen, just call."].exists)
    finishCallingSetup(app, expectCamera: true)
    finishBusinessSelection(app)
    try await callingFixture("hold-next-voice")
    let base = testBase
    addTeardownBlock {
      var request = URLRequest(url: try XCTUnwrap(URL(string: base + "/test/release-voice")))
      request.httpMethod = "POST"
      _ = try await URLSession.shared.data(for: request)
    }
    app.buttons["call-margaret"].tap()
    XCTAssertFalse(app.buttons["Start call"].exists)
    XCTAssertFalse(app.buttons["Talk about"].exists)
    XCTAssertTrue(app.staticTexts["Calling Margaret…"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.alerts.firstMatch.exists)
    capture(app, name: "One tap goes directly to the call")
    let mute = app.buttons["Mute"]
    let speaker = app.buttons["Speaker"]
    XCTAssertTrue(mute.isEnabled)
    XCTAssertTrue(speaker.isEnabled)
    mute.tap()
    speaker.tap()
    XCTAssertTrue(app.buttons["Unmute"].exists)
    XCTAssertEqual(speaker.value as? String, "On")
    capture(app, name: "Audio controls selected before Margaret answers")
    app.buttons["End call"].tap()
    XCTAssertTrue(app.buttons["call-margaret"].waitForExistence(timeout: 0.5))
    XCTAssertFalse(app.staticTexts["Ending call…"].exists)
    try await callingFixture("release-voice")
    app.terminate()
    app.launchEnvironment.removeValue(forKey: "MARGARET_TEST_CALLING_SETUP")
    app.launch()
    XCTAssertTrue(app.buttons["call-margaret"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["calling-setup-continue"].exists)
  }
  func testJobCallRetainsItsCustomerAndAccountHasPermissionSetup() async throws {
    let app = XCUIApplication()
    try await signIn(app)
    app.buttons["Add a job"].tap()
    app.textFields["Who’s it for?"].tap()
    app.textFields["Who’s it for?"].typeText("Photo quote customer")
    let title = app.descendants(matching: .any).matching(identifier: "job-title").firstMatch
    reveal(title, in: app)
    title.tap()
    title.typeText("Garden quote")
    reveal(app.buttons["Save job"], in: app)
    app.buttons["Save job"].tap()
    let call = app.buttons["call-about-job"]
    XCTAssertTrue(call.waitForExistence(timeout: 10))
    openNoteEditor(app)
    let note = app.textViews["Site note"]
    reveal(note, in: app)
    note.tap()
    note.typeText("This customer’s unfinished quote note")
    capture(app, name: "Job note keyboard before direct call")
    app.buttons["Close"].tap()
    reveal(call, in: app)
    try await callingFixture("hold-next-voice")
    let base = testBase
    addTeardownBlock {
      var request = URLRequest(url: try XCTUnwrap(URL(string: base + "/test/release-voice")))
      request.httpMethod = "POST"
      _ = try await URLSession.shared.data(for: request)
    }
    call.tap()
    XCTAssertTrue(
      app.staticTexts["Photo quote customer · Garden quote"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Start call"].exists)
    capture(app, name: "One tap job call retains customer context")
    app.buttons["End call"].tap()
    XCTAssertTrue(call.waitForExistence(timeout: 0.5))
    try await callingFixture("release-voice")
    openNoteEditor(app)
    XCTAssertEqual(note.value as? String, "This customer’s unfinished quote note")
    capture(app, name: "Job note preserved after direct call")
    app.buttons["Close"].tap()
    app.buttons["Back"].tap()
    app.buttons["Settings"].tap()
    app.buttons["Camera and microphone"].tap()
    XCTAssertTrue(app.buttons["calling-setup-continue"].waitForExistence(timeout: 5))
    capture(app, name: "Camera and microphone settings sheet")
    app.buttons["calling-setup-continue"].tap()
  }
  private func callingFixture(_ path: String) async throws {
    var request = URLRequest(url: try XCTUnwrap(URL(string: testBase + "/test/" + path)))
    request.httpMethod = "POST"
    let (_, response) = try await URLSession.shared.data(for: request)
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
  }
}
