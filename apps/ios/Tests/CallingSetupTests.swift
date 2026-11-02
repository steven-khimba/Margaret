import AVFAudio
import XCTest

@testable import Margaret

@MainActor final class CallingSetupTests: XCTestCase {
  func testPermissionIsRequestedOnlyFromTheExplicitSetupAction() async {
    var requests = 0
    var saved = false
    let permissions = CallPermissions(
      read: { .notDetermined },
      request: {
        requests += 1
        return true
      }, completed: false, persist: { saved = true })
    XCTAssertEqual(requests, 0)
    XCTAssertFalse(permissions.complete)
    await permissions.enableMicrophone()
    XCTAssertEqual(permissions.microphone, .allowed)
    XCTAssertFalse(permissions.complete)
    await permissions.enableMicrophone()
    XCTAssertEqual(requests, 1)
    permissions.finish()
    XCTAssertTrue(saved)
    XCTAssertTrue(permissions.complete)
  }
  func testDenialCanContinueAndDoesNotCauseAnotherSystemRequest() async {
    var requests = 0
    let permissions = CallPermissions(
      read: { .notDetermined },
      request: {
        requests += 1
        return false
      }, completed: false, persist: {})
    await permissions.enableMicrophone()
    await permissions.enableMicrophone()
    XCTAssertEqual(requests, 1)
    XCTAssertEqual(permissions.microphone, .denied)
    permissions.finish()
    XCTAssertTrue(permissions.complete)
  }
  func testNotNowDoesNotRequestAccessOrPreventSignIn() {
    let permissions = CallPermissions(
      read: { .notDetermined },
      request: {
        XCTFail("Unexpected prompt")
        return false
      }, completed: false, persist: {})
    permissions.finish()
    XCTAssertTrue(permissions.complete)
    XCTAssertEqual(permissions.microphone, .notDetermined)
  }
  func testStorageFailureHasAnExplicitWayToContinue() {
    let permissions = CallPermissions(
      read: { .denied }, completed: false, persist: { throw CocoaError(.fileWriteNoPermission) })
    permissions.finish()
    XCTAssertFalse(permissions.complete)
    XCTAssertNotNil(permissions.error)
    permissions.continueWithoutSaving()
    XCTAssertTrue(permissions.complete)
  }
  func testRingbackStartsBeforeAvailabilityAndStopsOnCancellation() async {
    var pending: CheckedContinuation<Data, Error>?
    let api = VoiceAPI { _, _, _ in try await withCheckedThrowingContinuation { pending = $0 } }
    let tone = VoiceFixtureTone()
    let transport = VoiceFixtureTransport()
    let call = VoiceSession(api: api, transport: transport, tone: tone)
    let starting = Task { await call.start() }
    await Task.yield()
    XCTAssertEqual(tone.starts, 1)
    XCTAssertEqual(transport.offers, 0)
    await call.end()
    pending?.resume(returning: Data("{\"available\":true}".utf8))
    await starting.value
    XCTAssertEqual(tone.stops, 1)
    XCTAssertEqual(call.phase, .ended)
    await call.end()
    XCTAssertEqual(tone.stops, 1)
  }
  func testCameraFollowsMicrophoneAndUsesItsOwnExplicitAction() async {
    var requests = 0
    let permissions = CallPermissions(
      read: { .notDetermined }, request: { true }, readCamera: { .notDetermined },
      requestCamera: {
        requests += 1
        return true
      }, completed: false, persist: {})
    XCTAssertEqual(permissions.stage, .microphone)
    await permissions.enableMicrophone()
    XCTAssertEqual(permissions.stage, .camera)
    XCTAssertEqual(requests, 0)
    await permissions.enableCamera()
    await permissions.enableCamera()
    XCTAssertEqual(requests, 1)
    XCTAssertEqual(permissions.camera, .allowed)
    XCTAssertEqual(permissions.stage, .ready)
    XCTAssertFalse(permissions.complete)
    permissions.finish()
    XCTAssertTrue(permissions.complete)
  }
  func testCameraDenialAndSkippingMicrophoneDoNotBlockSignIn() async {
    let permissions = CallPermissions(
      read: { .notDetermined }, readCamera: { .notDetermined }, requestCamera: { false },
      completed: false, persist: {})
    permissions.advanceToCamera()
    XCTAssertEqual(permissions.microphone, .notDetermined)
    await permissions.enableCamera()
    XCTAssertEqual(permissions.stage, .camera)
    XCTAssertEqual(permissions.camera, .denied)
    permissions.finish()
    XCTAssertTrue(permissions.complete)
  }
  func testNativeRingbackStopsBeforeAudioOnlyCallHandoff() async throws {
    executionTimeAllowance = 30
    guard AVAudioApplication.shared.recordPermission == .granted else {
      XCTFail("Install the simulator app and grant microphone access before the native audio tests.")
      return
    }
    let transport = NativeVoiceTransport()
    defer { transport.close() }
    XCTAssertEqual(RingbackWave.data.count, 44 + 11025 * 3 * 2)
    let tone = NativeCallTone()
    await tone.start()
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertTrue(tone.isPlaying, tone.failure ?? "Ringback did not start")
    XCTAssertEqual(tone.duration, 3, accuracy: 0.01)
    await tone.stop()
    XCTAssertFalse(tone.isPlaying)
    let offer = try await transport.offer()
    XCTAssertTrue(offer.contains("m=audio"))
    XCTAssertFalse(offer.contains("m=video"))
    let answer = offer.replacingOccurrences(of: "a=setup:actpass", with: "a=setup:active")
    try await transport.accept(answer)
    transport.close()
  }
}
