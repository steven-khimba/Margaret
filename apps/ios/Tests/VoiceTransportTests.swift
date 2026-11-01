import XCTest
@testable import Margaret

@MainActor final class VoiceTransportTests: XCTestCase {
  func testNativeOfferUsesAudioOnlyAndCompletesAcrossTheSDKCallback() async throws {
    let transport = NativeVoiceTransport(permission: { true })
    defer { transport.close() }
    let offer = try await transport.offer()
    XCTAssertTrue(offer.hasPrefix("v=0"))
    XCTAssertTrue(offer.contains("m=audio"))
    XCTAssertFalse(offer.contains("m=video"))
  }
}
