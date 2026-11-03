import XCTest

@testable import Margaret

@MainActor final class VoiceCaptureTests: XCTestCase {
  private func begin(
    _ codes: VoiceCaptureCoordinator, kind: CodeKind = .eircode, id: String = "begin"
  ) {
    codes.receive(
      .init(id: id, readback: false, request: .init(kind: kind, customer: "Public venue")))
  }
  private func show(
    _ codes: VoiceCaptureCoordinator, value: String = "D02 XR20", id: String = "show",
    token: String? = nil, required: Bool = true
  ) {
    codes.receive(
      .init(
        id: id, readback: true,
        request: .init(
          kind: codes.capture?.kind ?? .eircode,
          customer: "Public venue", value: value, confirmationRequired: required,
          captureID: token ?? codes.capture?.id)))
  }
  private func fragment(
    _ codes: VoiceCaptureCoordinator, _ text: String, id: String, start: Int = 100
  ) {
    codes.receive(.init(id: id, text: text, startMs: start, endMs: start + 10))
  }
  private func ready(_ codes: VoiceCaptureCoordinator, _ transport: VoiceFixtureTransport) throws {
    let command = try XCTUnwrap(transport.captureCommands.last)
    codes.receive(.init(commandID: command.commandID, endMs: 100))
  }
  func testPartialInputRequiresMatchingTimelineBoundaryAndNeverCollectsOldSpeech() throws {
    let transport = VoiceFixtureTransport()
    let codes = VoiceCaptureCoordinator(transport: transport, display: CallEircodeState())
    begin(codes)
    fragment(codes, "old customer", id: "old")
    codes.receive(.init(commandID: "stale command", endMs: 0))
    XCTAssertEqual(codes.capture?.raw, "")
    XCTAssertEqual(codes.capture?.ready, false)
    try ready(codes, transport)
    fragment(codes, "late old customer", id: "late", start: 50)
    fragment(codes, "dee zero two ", id: "one")
    fragment(codes, "dee zero two ", id: "one")
    XCTAssertEqual(CodeValue.preview(codes.capture?.raw ?? "", kind: .eircode), "D02")
    fragment(codes, "ex are two ohh", id: "two", start: 110)
    XCTAssertEqual(CodeValue.normalize(codes.capture?.raw ?? "", kind: .eircode), "D02 XR20")
    XCTAssertEqual(transport.results.count, 1)
    codes.close()
  }
  func testConfirmationFreezesExactValueConsumesOnceAndDoesNotSaveAnything() throws {
    let transport = VoiceFixtureTransport()
    let codes = VoiceCaptureCoordinator(transport: transport, display: CallEircodeState())
    begin(codes)
    try ready(codes, transport)
    show(codes)
    XCTAssertTrue(codes.awaitingConfirmation)
    XCTAssertEqual(transport.resultIDs, ["begin"])
    fragment(codes, "different details", id: "later")
    show(codes, value: "T12 AB12", id: "busy")
    XCTAssertEqual(codes.readback?.value, "D02 XR20")
    XCTAssertEqual(transport.results.last?.status, "busy_waiting_for_on_screen_confirmation")
    codes.confirm("stale button")
    XCTAssertTrue(codes.awaitingConfirmation)
    codes.confirm("show")
    codes.confirm("show")
    XCTAssertEqual(transport.resultIDs.filter { $0 == "show" }.count, 1)
    XCTAssertEqual(transport.results.last?.status, "information_confirmed_on_screen")
    XCTAssertEqual(transport.results.last?.value, "D02 XR20")
    XCTAssertNil(transport.results.last?.jobID)
    XCTAssertTrue(transport.confirmations.isEmpty)
    XCTAssertNil(codes.capture)
    XCTAssertNil(codes.readback)
    fragment(codes, "unrelated later conversation", id: "after-confirm")
    show(codes, value: "T12 AB12", id: "late-readback")
    XCTAssertNil(codes.readback)
    XCTAssertEqual(transport.results.last?.status, "stale_capture_start_again")
    codes.close()
  }
  func testManualOverrideCorrectionAndOldCaptureCannotReplaceNewDetail() throws {
    let transport = VoiceFixtureTransport()
    let codes = VoiceCaptureCoordinator(transport: transport, display: CallEircodeState())
    begin(codes)
    let old = try XCTUnwrap(codes.capture?.id)
    show(codes)
    codes.override(.phone)
    XCTAssertEqual(transport.results.last?.status, "needs_correction")
    XCTAssertNil(codes.readback)
    XCTAssertNotEqual(codes.capture?.id, old)
    show(codes, value: "0871234567", id: "stale", token: old)
    XCTAssertEqual(transport.results.last?.status, "stale_capture_start_again")
    XCTAssertNil(codes.readback)
    show(codes, value: "oh eight seven one two three four five six seven", id: "phone")
    XCTAssertEqual(codes.readback?.value, "0871234567")
    codes.correct("show")
    XCTAssertEqual(codes.readback?.id, "phone")
    codes.correct("phone")
    XCTAssertNil(codes.readback)
    XCTAssertEqual(transport.results.last?.status, "needs_correction")
    codes.close()
  }
  func testPresetsRequireConfirmationWhileOptionalReadbackNeverClaimsConfirmation() {
    let transport = VoiceFixtureTransport()
    let codes = VoiceCaptureCoordinator(transport: transport, display: CallEircodeState())
    begin(codes, kind: .county)
    codes.choosePreset("Invented")
    XCTAssertNil(codes.readback)
    codes.choosePreset("Cork")
    XCTAssertTrue(codes.awaitingConfirmation)
    let id = codes.readback?.id ?? "missing"
    codes.confirm(id)
    codes.confirm(id)
    XCTAssertEqual(transport.confirmations.count, 1)
    XCTAssertEqual(transport.confirmations.first?.1, "Cork")
    codes.override(.text)
    show(codes, value: "Use the side entrance", id: "text", required: false)
    XCTAssertFalse(codes.awaitingConfirmation)
    XCTAssertEqual(codes.readback?.confirmed, false)
    XCTAssertEqual(transport.results.last?.status, "readback_shown_unconfirmed")
    codes.close()
    codes.confirm("text")
    show(codes, id: "after-close")
    fragment(codes, "secret", id: "closed")
    XCTAssertNil(codes.capture)
    XCTAssertNil(codes.readback)
    XCTAssertEqual(transport.confirmations.count, 1)
  }
  func testManualModeWinsOverDelayedBeginAndMissingAcknowledgementHasAnHonestFallback() async throws {
    let transport = VoiceFixtureTransport()
    let codes = VoiceCaptureCoordinator(transport: transport, display: CallEircodeState(),
      readinessTimeout: .milliseconds(5))
    codes.override(.phone)
    let token = codes.capture?.id
    begin(codes, id: "late-automatic")
    XCTAssertEqual(codes.capture?.kind, .phone)
    XCTAssertEqual(codes.capture?.id, token)
    XCTAssertEqual(transport.results.last?.kind, .phone)
    try await Task.sleep(for: .milliseconds(25))
    XCTAssertNotNil(codes.notice)
    XCTAssertEqual(codes.capture?.raw, "")
    show(codes, value: "0871234567", id: "complete-without-live-text")
    XCTAssertTrue(codes.awaitingConfirmation)
    XCTAssertNil(codes.notice)
    codes.close()
  }
  func testBoundedFragmentsPauseHonestlyAndDuplicateAcknowledgementCannotRestartThem() throws {
    let transport = VoiceFixtureTransport()
    let codes = VoiceCaptureCoordinator(transport: transport, display: CallEircodeState())
    begin(codes, kind: .text)
    try ready(codes, transport)
    for index in 0...256 { fragment(codes, "a", id: String(index), start: 100 + index) }
    XCTAssertEqual(codes.capture?.raw.count, 256)
    XCTAssertEqual(codes.capture?.ready, false)
    XCTAssertNotNil(codes.notice)
    try ready(codes, transport)
    XCTAssertEqual(codes.capture?.ready, false)
    codes.restart()
    XCTAssertEqual(codes.capture?.raw, "")
    XCTAssertNil(codes.notice)
    codes.close()
  }
  func testTransportFailureClearsTheCardAndNeverReportsFalseConfirmation() {
    let transport = VoiceFixtureTransport()
    let codes = VoiceCaptureCoordinator(transport: transport, display: CallEircodeState())
    var failures = 0
    transport.onEvent = { if case .failed = $0 { failures += 1 } }
    begin(codes)
    show(codes)
    transport.failCapture = true
    codes.confirm("show")
    codes.confirm("show")
    XCTAssertNil(codes.capture)
    XCTAssertNil(codes.readback)
    XCTAssertEqual(failures, 1)
    XCTAssertEqual(transport.resultIDs, ["begin"])
    codes.override(.text)
    XCTAssertNil(codes.capture)
  }
  func testInvalidCodesAreRejectedAndRestartDropsBothRawSpeechAndPendingButtons() {
    let transport = VoiceFixtureTransport()
    let codes = VoiceCaptureCoordinator(transport: transport, display: CallEircodeState())
    begin(codes)
    show(codes, value: "D99 AB12", id: "invalid")
    XCTAssertNil(codes.readback)
    XCTAssertEqual(transport.results.last?.status, "invalid_detail_ask_to_repeat_or_correct")
    show(codes)
    codes.stop()
    XCTAssertNil(codes.capture)
    XCTAssertEqual(transport.results.last?.status, "needs_correction")
    codes.confirm("show")
    XCTAssertFalse(transport.results.contains { $0.status == "information_confirmed_on_screen" })
    codes.close()
  }
}
