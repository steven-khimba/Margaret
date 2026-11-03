import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class JobArchiveVisualTests: XCTestCase {
  func testArchiveAndRestoreStatesInBothThemesAndTextSizes() async throws {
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
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        try await controls(window, dark: dark, large: large)
        try await lists(window, dark: dark, large: large)
      }
    }
  }
  private func job(archived: Bool) -> Job {
    Job(
      id: "archive-visual", title: "Patio repair", customer: "Niamh Byrne", site: "Dublin",
      status: "in_progress", customerID: "customer-a", contextVersion: 1, version: 1,
      archivedAt: archived ? "2026-11-03T10:00:00.000Z" : nil)
  }
  private func controls(_ window: UIWindow, dark: Bool, large: Bool) async throws {
    for archived in [false, true] {
      for state in ["ready", "busy", "uncertain", "conflict"] {
        let model = JobArchiveModel(api: DocumentAPI { _, _, _, _, _ in Data() })
        model.busy = state == "busy"
        model.blocked = state == "conflict"
        if state == "uncertain" {
          model.error =
            "Couldn’t confirm the change. Try again to retry safely, or go back and refresh your jobs."
        }
        if state == "conflict" {
          model.error =
            "This job changed or is unavailable. Go back and refresh your jobs before trying again."
        }
        let selected = job(archived: archived)
        let session = AuthSession(
          serviceURL: URL(string: "https://fixture.example.test"),
          transport: { request in
            let response = try XCTUnwrap(HTTPURLResponse(
              url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data(#"{"customer_id":"customer-a","context_version":1,"notes":[]}"#.utf8), response)
          })
        session.businessID = "business"
        session.businesses = [Business(id: "business", name: "Garden care", role: "owner")]
        let store = MargaretStore(session: session)
        if archived { store.archivedJobs = [selected] } else { store.jobs = [selected] }
        window.rootViewController = UIHostingController(
          rootView: NavigationStack {
            JobView(store: store, job: selected, archiveModel: model)
          }.environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
        try await capture(window, name: "Archive \(archived) \(state) \(dark) \(large)", large: large)
      }
    }
  }
  private func lists(_ window: UIWindow, dark: Bool, large: Bool) async throws {
    for state in ["populated", "empty", "loading", "error"] {
      let session = AuthSession(serviceURL: URL(string: "https://fixture.example.test"))
      let store = MargaretStore(session: session)
      let rows = state == "populated" ? [job(archived: true)] : []
      let model = ArchivedJobsModel(
        api: DocumentAPI { _, _, _, _, _ in
          if state == "error" { throw URLError(.notConnectedToInternet) }
          return try JSONEncoder().encode(rows)
        })
      model.busy = state == "loading"
      window.rootViewController = UIHostingController(
        rootView: NavigationStack {
          ArchivedJobsView(store: store, model: model)
        }.environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
      try await capture(window, name: "Archived list \(state) \(dark) \(large)", large: large)
    }
  }
  private func capture(_ window: UIWindow, name: String, large: Bool) async throws {
    try await Task.sleep(for: .milliseconds(350))
    record(window, name: name)
    if large {
      scrollToBottom(window)
      try await Task.sleep(for: .milliseconds(100))
      record(window, name: name + " lower")
    }
  }
  private func scrollToBottom(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      let offset = max(0, scroll.contentSize.height - scroll.bounds.height)
      scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
    }
    for child in view.subviews { scrollToBottom(child) }
  }
  private func record(_ window: UIWindow, name: String) {
    window.layoutIfNeeded()
    let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
    let attachment = XCTAttachment(
      image: renderer.image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
      })
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
