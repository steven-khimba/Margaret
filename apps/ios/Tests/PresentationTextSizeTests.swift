import Observation
import SwiftUI
import XCTest
@testable import Margaret

@MainActor final class PresentationTextSizeTests: XCTestCase {
  func testAllPresentationFormsPreserveNormalAndAccessibilityTextSizes() async throws {
    for mode in 0..<4 {
      for size in [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility5] {
        try await check(mode: mode, size: size)
      }
    }
  }
  private func check(mode: Int, size: DynamicTypeSize) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    var observed: [DynamicTypeSize] = []
    var dismissals = 0
    let state = PresentationState()
    window.rootViewController = UIHostingController(rootView: Host(state: state, mode: mode,
      dismissed: { dismissals += 1 }, observed: { observed.append($0) })
      .environment(\.dynamicTypeSize, size))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      window.rootViewController = nil
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(100))
    state.shown = true
    state.item = Item()
    for _ in 0..<20 {
      if !observed.isEmpty { break }
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertEqual(observed.last, size, "Presentation mode \(mode) lost \(size)")
    state.shown = false
    state.item = nil
    for _ in 0..<20 {
      if dismissals > 0 { break }
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertEqual(dismissals, 1, "Presentation must retain its dismissal callback")
  }
  struct Item: Identifiable { let id = UUID() }
  @MainActor @Observable final class PresentationState {
    var shown = false
    var item: Item?
  }
  private struct Probe: View {
    @Environment(\.dynamicTypeSize) private var size
    let observed: (DynamicTypeSize) -> Void
    var body: some View {
      Text("Presentation text size").onAppear { observed(size) }
    }
  }
  private struct Host: View {
    @Bindable var state: PresentationState
    let mode: Int
    let dismissed: () -> Void
    let observed: (DynamicTypeSize) -> Void
    @ViewBuilder var body: some View {
      switch mode {
      case 0:
        Text("Boolean sheet").margaretSheet(isPresented: $state.shown, onDismiss: dismissed) {
          Probe(observed: observed)
        }
      case 1:
        Text("Item sheet").margaretSheet(item: $state.item, onDismiss: dismissed) { _ in
          Probe(observed: observed)
        }
      case 2:
        Text("Boolean full-screen").margaretFullScreenCover(isPresented: $state.shown, onDismiss: dismissed) {
          Probe(observed: observed)
        }
      default:
        Text("Item full-screen").margaretFullScreenCover(item: $state.item, onDismiss: dismissed) { _ in
          Probe(observed: observed)
        }
      }
    }
  }
}
