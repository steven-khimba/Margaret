import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class LearningVisualTests: XCTestCase {
  func testForgetMemoriesControlStates() async throws {
    for _ in 0..<40 where UIApplication.shared.connectedScenes.isEmpty {
      try await Task.sleep(for: .milliseconds(100))
    }
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let previous = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      previous?.makeKey()
    }
    for dark in [false, true] {
      for large in [false, true] {
        for state in ["ready", "busy", "error", "complete"] {
          let model = ForgetMemoriesModel(api: DocumentAPI { _, _, _, _, _ in Data() })
          model.busy = state == "busy"
          model.forgotten = state == "complete"
          if state == "error" {
            model.error =
              "Couldn’t confirm that memories were forgotten. Try again to retry safely."
          }
          window.overrideUserInterfaceStyle = dark ? .dark : .light
          window.rootViewController = UIHostingController(
            rootView: VStack(spacing: 0) {
              MargaretHeader(title: "Settings")
              MargaretPage { ForgetMemoriesControl(model: model, business: "Fixture business") }
            }.environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
          try await image(window, name: "Forget \(state) \(dark) \(large)")
        }
      }
    }
  }
  func testLearningScreensInLightDarkAndAccessibility() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        try await capture(dark: dark, large: large)
      }
    }
  }
  private func capture(dark: Bool, large: Bool) async throws {
    let session = fixtureSession()
    let store = MargaretStore(session: session)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let previous = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    let size: DynamicTypeSize = large ? .accessibility5 : .large
    window.rootViewController = UIHostingController(
      rootView: ForgetMemoriesControl(
        model: ForgetMemoriesModel(api: DocumentAPI { _, _, _, _, _ in Data() }),
        business: "Fixture business"
      ).environment(\.dynamicTypeSize, size))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      previous?.makeKey()
    }
    try await image(window, name: "Forget memories \(dark) \(large)")
    try await captureCalling(window, dark: dark, large: large, size: size)
    let job = Job(
      id: "fixture-job", title: "Fixture work", customer: "Fixture customer", site: "North site",
      status: "enquiry")
    window.rootViewController = UIHostingController(
      rootView: CustomerLinkView(store: store, job: job).environment(\.dynamicTypeSize, size))
    try await image(window, name: "Customer link \(dark) \(large)")
    try await captureDrafts(store, window: window, dark: dark, large: large, size: size)
  }
  private func captureCalling(
    _ window: UIWindow, dark: Bool, large: Bool, size: DynamicTypeSize
  ) async throws {
    let initial = CallPermissions(
      read: { .notDetermined }, readCamera: { .notDetermined }, completed: false, persist: {})
    let allowed = CallPermissions(
      read: { .allowed }, readCamera: { .allowed }, completed: false, persist: {})
    let camera = CallPermissions(
      read: { .allowed }, readCamera: { .notDetermined }, completed: false, persist: {})
    let cameraDenied = CallPermissions(
      read: { .allowed }, readCamera: { .denied }, completed: false, persist: {})
    let denied = CallPermissions(
      read: { .denied }, readCamera: { .notDetermined }, completed: false, persist: {})
    let failure = failedPermissions(microphone: .denied, camera: .notDetermined)
    let cameraFailure = failedPermissions(microphone: .allowed, camera: .denied)
    let readyFailure = failedPermissions(microphone: .allowed, camera: .allowed)
    var pendingCamera: CheckedContinuation<Bool, Never>?
    let cameraBusy = CallPermissions(
      read: { .allowed }, readCamera: { .notDetermined },
      requestCamera: { await withCheckedContinuation { pendingCamera = $0 } }, completed: false,
      persist: {})
    let requestingCamera = Task { await cameraBusy.enableCamera() }
    var pending: CheckedContinuation<Bool, Never>?
    let busy = CallPermissions(
      read: { .notDetermined },
      request: { await withCheckedContinuation { pending = $0 } }, completed: false, persist: {})
    let requesting = Task { await busy.enableMicrophone() }
    await Task.yield()
    for (name, permissions) in [
      ("Welcome", initial), ("Ready", allowed), ("Denied", denied),
      ("Save error", failure), ("Requesting", busy), ("Camera", camera),
      ("Camera denied", cameraDenied), ("Camera requesting", cameraBusy),
      ("Camera save error", cameraFailure), ("Ready save error", readyFailure)
    ] {
      window.rootViewController = UIHostingController(
        rootView: CallingWelcomeView(permissions: permissions).environment(\.dynamicTypeSize, size))
      try await image(window, name: "Calling \(name) \(dark) \(large)")
      if large { try await bottomImage(window, name: "Calling \(name) actions \(dark)") }
    }
    pending?.resume(returning: false)
    pendingCamera?.resume(returning: false)
    await requesting.value
    await requestingCamera.value
    window.rootViewController = UIHostingController(
      rootView: Text("Margaret.").sheet(isPresented: .constant(true)) {
        CallingPermissionSheet(permissions: allowed).environment(\.dynamicTypeSize, size)
      })
    try await image(window, name: "Permission sheet \(dark) \(large)")
    if large { try await bottomImage(window, name: "Permission sheet actions \(dark)") }
  }
  private func failedPermissions(microphone: CaptureAccess, camera: CaptureAccess)
    -> CallPermissions {
    let permissions = CallPermissions(
      read: { microphone }, readCamera: { camera }, completed: false,
      persist: { throw CocoaError(.fileWriteNoPermission) })
    permissions.finish()
    return permissions
  }
  private func captureDrafts(
    _ store: MargaretStore, window: UIWindow, dark: Bool, large: Bool, size: DynamicTypeSize
  ) async throws {
    let original = Job(
      id: "fixture-job", title: "Fixture work", customer: "Original customer", site: "North site",
      status: "enquiry", customerID: "customer-a", contextVersion: 1)
    let relinked = Job(
      id: "fixture-job", title: "Fixture work", customer: "New customer", site: "North site",
      status: "enquiry", customerID: "customer-b", contextVersion: 2)
    store.memory.notes[original.id] = nil
    defer { store.memory.notes[original.id] = nil }
    store.memory.updateNote(job: original, text: "Original customer’s unfinished note")
    store.jobs = [relinked]
    window.rootViewController = UIHostingController(
      rootView: JobView(store: store, job: relinked).environment(\.dynamicTypeSize, size))
    try await image(window, name: "Relinked draft blocked \(dark) \(large)")
    if large { try await bottomImage(window, name: "Relinked draft actions \(dark)") }
    store.memory.notes[original.id] = nil
    store.memory.notes[original.id] = "Preserved legacy note without a customer reference"
    window.rootViewController = UIHostingController(
      rootView: JobView(store: store, job: relinked).environment(\.dynamicTypeSize, size))
    try await image(window, name: "Legacy draft blocked \(dark) \(large)")
    if large { try await bottomImage(window, name: "Legacy draft actions \(dark)") }
  }
  private func bottomImage(_ window: UIWindow, name: String) async throws {
    func scrollViews(_ view: UIView) -> [UIScrollView] {
      let current = (view as? UIScrollView).map { [$0] } ?? []
      return current + view.subviews.flatMap { scrollViews($0) }
    }
    if let scroll = scrollViews(window).filter({ $0.contentSize.height > $0.bounds.height })
      .max(by: { $0.bounds.height < $1.bounds.height }) {
      scroll.setContentOffset(
        CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
    }
    try await image(window, name: name)
  }
  private func fixtureSession() -> AuthSession {
    return AuthSession(
      serviceURL: URL(string: "https://fixture.example"),
      transport: { request in
        let body: String
        switch request.url?.path {
        case "/api/customers":
          body =
            "[{\"id\":\"customer-a\",\"name\":\"Fixture customer\",\"email\":\"\",\"site\":\"North site\"}]"
        case "/api/learning/settings":
          body = "{\"enabled\":0,\"generation\":1,\"available\":false,\"used\":0,\"cap\":100}"
        case "/api/learning/memories": body = "{\"memories\":[]}"
        case "/api/conversations": body = "[]"
        case "/api/jobs/fixture-job":
          let query = URLComponents(
            url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?.queryItems
          let customer = query?.first { $0.name == "customerId" }?.value ?? "customer-a"
          let version = query?.first { $0.name == "contextVersion" }?.value ?? "1"
          body =
            "{\"id\":\"fixture-job\",\"version\":1,\"customer_id\":\"\(customer)\","
            + "\"context_version\":\(version),\"notes\":[]}"
        case "/api/voice": body = "{\"available\":true}"
        default: body = "{\"error\":\"Fixture unavailable\"}"
        }
        let response = try XCTUnwrap(
          HTTPURLResponse(
            url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil))
        return (Data(body.utf8), response)
      })
  }
  private func image(_ window: UIWindow, name: String) async throws {
    try await Task.sleep(for: .milliseconds(350))
    window.layoutIfNeeded()
    let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
    let picture = renderer.image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: picture)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
