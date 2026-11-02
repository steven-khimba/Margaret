import CryptoKit
import SwiftUI
import XCTest
@testable import Margaret

@MainActor final class VoiceOrbVisualTests: XCTestCase {
  func testOrbMovesOnlyDuringVisibleActiveCalls() async throws {
    try await review(name: "Active orb", moving: true)
    try await review(name: "Reduce Motion orb", reduceMotion: true)
    try await review(name: "Muted orb", muted: true)
    try await review(name: "Background orb", scenePhase: .background)
    try await review(name: "Covered orb", visible: false)
    try await review(name: "Ended orb", phase: .ended)
  }

  private func review(
    name: String, moving: Bool = false, reduceMotion: Bool = false, muted: Bool = false,
    visible: Bool = true, scenePhase: ScenePhase = .active, phase: VoiceSession.Phase = .connected
  ) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = .dark
    window.rootViewController = UIHostingController(rootView:
      VoiceOrb(phase: phase, muted: muted, visible: visible, reduceMotion: reduceMotion)
        .frame(width: 280, height: 280)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(MargaretTheme.ground)
        .environment(\.scenePhase, scenePhase))
    window.makeKeyAndVisible()
    defer { window.isHidden = true; original?.makeKey() }
    try await Task.sleep(for: .milliseconds(250))
    let first = record(window, name: name + " first")
    try await Task.sleep(for: .milliseconds(350))
    let second = record(window, name: name + " later")
    let firstHash = SHA256.hash(data: try XCTUnwrap(first.pngData()))
    let secondHash = SHA256.hash(data: try XCTUnwrap(second.pngData()))
    if moving { XCTAssertNotEqual(firstHash, secondHash, name) } else { XCTAssertEqual(firstHash, secondHash, name) }
  }

  private func record(_ window: UIWindow, name: String) -> UIImage {
    window.layoutIfNeeded()
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
    return image
  }
}
