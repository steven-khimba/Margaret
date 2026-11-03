import SwiftUI
import XCTest

@testable import Margaret

@MainActor final class NotebookVisualTests: XCTestCase {
  func testNotebookAndEditorInLightDarkAndAccessibilityText() async throws {
    for dark in [false, true] {
      for large in [false, true] {
        let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
        let job = Job(
          id: "notebook-visual", title: "Patio repair", customer: "Niamh Byrne", site: "",
          status: "enquiry", customerID: "customer-visual", contextVersion: 1)
        for state in ["notes", "empty", "error"] {
          let store = store(job: job, state: state)
          try await capture(
            JobView(store: store, job: job), name: "Notebook \(state) \(variant)",
            dark: dark, large: large)
        }
        let store = store(job: job, state: "notes")
        try await capture(
          editor(store: store, job: job, large: large), name: "Empty editor \(variant)",
          dark: dark, large: large)
        store.memory.updateNote(job: job, text: "Bring the narrow wheelbarrow.")
        try await capture(
          editor(store: store, job: job, large: large), name: "Draft editor \(variant)",
          dark: dark, large: large)
        store.jobs = [
          Job(
            id: job.id, title: job.title, customer: "New customer", site: "", status: "enquiry",
            customerID: "new-customer", contextVersion: 2)
        ]
        try await capture(
          editor(store: store, job: job, large: large), name: "Stale draft editor \(variant)",
          dark: dark, large: large)
        store.memory.notes[job.id] = nil
      }
    }
  }

  func testAttachmentDraftsAndSavedFilesInLightDarkAndAccessibilityText() async throws {
    let job = Job(
      id: "attachments-visual", title: "Gate measurements", customer: "Public venue", site: "",
      status: "enquiry", customerID: "customer-visual", contextVersion: 1)
    for dark in [false, true] {
      for large in [false, true] {
        let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
        let store = store(job: job, state: "attachments")
        try await capture(
          JobView(store: store, job: job), name: "Saved attachment notebook \(variant)", dark: dark,
          large: large)
        try store.memory.addAttachment(
          job: job, name: "Gate measurements.txt", contentType: "text/plain",
          data: Data("Gate width: 90 cm".utf8))
        try await capture(
          editor(store: store, job: job, large: large), name: "Attachment-only draft \(variant)",
          dark: dark, large: large)
        store.memory.updateNote(job: job, text: "Bring the narrow wheelbarrow.")
        try await capture(
          editor(store: store, job: job, large: large),
          name: "Text and attachment draft \(variant)", dark: dark, large: large)
      }
    }
  }

  func testNoteDatesDecodeBothServerFormatsAndLegacyNotes() throws {
    let prefix = "{\"id\":\"note\",\"body\":\"Remember the gate\""
    for suffix in [
      ",\"created_at\":\"2026-11-02T08:40:00.123Z\"}",
      ",\"created_at\":\"2026-11-02T08:40:00Z\"}"
    ] {
      let note = try JSONDecoder().decode(SiteNote.self, from: Data((prefix + suffix).utf8))
      XCTAssertNotNil(note.savedDate)
    }
    for suffix in ["}", ",\"created_at\":\"invalid\"}"] {
      let note = try JSONDecoder().decode(SiteNote.self, from: Data((prefix + suffix).utf8))
      XCTAssertNil(note.savedDate)
    }
  }

  func testPendingSavesInLightDarkAndAccessibilityText() async throws {
    let job = Job(
      id: "pending-visual", title: "Patio repair", customer: "Niamh Byrne", site: "",
      status: "enquiry", customerID: "customer-visual", contextVersion: 1)
    for dark in [false, true] {
      for large in [false, true] {
        let variant = "\(dark ? "dark" : "light") \(large ? "accessibility" : "regular")"
        let store = store(job: job, state: "notes")
        store.memory.updateNote(job: job, text: "Bring the narrow wheelbarrow.")
        store.memory.setNoteExclusion(jobID: job.id, excluded: true)
        _ = try store.memory.beginNote(
          jobID: job.id,
          input: NoteSubmission(
            text: "Bring the narrow wheelbarrow.", excludeLearning: true,
            customerId: "customer-visual", contextVersion: 1), operation: "pending")
        try await capture(
          editor(store: store, job: job, large: large), name: "Pending note \(variant)",
          dark: dark, large: large)
        store.memory.enquiry = EnquiryDraft(
          customer: job.customer, title: job.title, site: "Dublin", customerId: "customer-visual")
        _ = try store.memory.beginEnquiry(store.memory.enquiry, operation: "pending-job")
        try await capture(
          EnquiryView(store: store, onCreated: { _ in }), name: "Pending enquiry \(variant)",
          dark: dark, large: large)
      }
    }
  }

  private func store(job: Job, state: String) -> MargaretStore {
    let session = AuthSession(
      serviceURL: URL(string: "https://\(UUID().uuidString).example.test"),
      transport: { request in
        if state == "error" { throw URLError(.notConnectedToInternet) }
        var notes =
          state == "empty"
          ? "[]"
          : """
          [{"id":"gate","body":"Side gate is 90 cm wide.","created_at":"2026-11-02T08:40:00.000Z"},
          {"id":"patio","body":"Customer would like a quote for the rear patio.","created_at":"2026-11-01T16:20:00Z"}]
          """
        if state == "attachments" {
          let file = NoteFile(
            id: "33333333-3333-4333-8333-333333333333", name: "Gate measurements.txt",
            contentType: "text/plain", byteCount: 17, hash: NoteFile.fingerprint(Data("Gate width: 90 cm".utf8)))
          let saved = SiteNote(
            id: "file-note", body: "", createdAt: "2026-11-03T00:00:00Z", attachments: [file])
          notes = try XCTUnwrap(String(data: JSONEncoder().encode([saved]), encoding: .utf8))
        }
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(
          HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        if url.path == "/api/customers" {
          let customer = CustomerRecord(
            id: "customer-visual", name: job.customer, email: "", site: "Dublin")
          return (try JSONEncoder().encode([customer]), response)
        }
        return (
          Data(
            "{\"customer_id\":\"customer-visual\",\"context_version\":1,\"notes\":\(notes)}".utf8),
          response
        )
      })
    let store = MargaretStore(session: session)
    store.jobs = [job]
    return store
  }

  private func editor(store: MargaretStore, job: Job, large: Bool) -> some View {
    JobView(store: store, job: job)
      .sheet(isPresented: .constant(true)) {
        NoteEditorView(store: store, job: job, onSaved: {})
          .environment(\.dynamicTypeSize, large ? .accessibility5 : .large)
          .presentationDetents([.large])
      }
  }

  private func capture<Content: View>(
    _ content: Content, name: String, dark: Bool, large: Bool
  ) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let original = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.rootViewController = UIHostingController(
      rootView:
        content.environment(\.dynamicTypeSize, large ? .accessibility5 : .large))
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      original?.makeKey()
    }
    try await Task.sleep(for: .milliseconds(650))
    window.layoutIfNeeded()
    record(window, name: name)
    do {
      scrollToBottom(window)
      try await Task.sleep(for: .milliseconds(150))
      record(window, name: name + " lower")
    }
  }

  private func scrollToBottom(_ view: UIView) {
    if let scroll = view as? UIScrollView {
      scroll.setContentOffset(
        CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
    }
    for child in view.subviews { scrollToBottom(child) }
  }

  private func record(_ window: UIWindow, name: String) {
    window.layoutIfNeeded()
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
