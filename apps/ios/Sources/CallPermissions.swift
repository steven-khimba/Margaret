import AVFAudio
import AVFoundation
import Foundation
import Observation

enum CaptureAccess { case notDetermined, allowed, denied }

private struct CallingSetupReceipt: Codable {
  let version: Int
  let complete: Bool
  static let location = URL.applicationSupportDirectory.appending(path: "calling-setup.json")
  static func completed() -> Bool {
    guard let data = try? Data(contentsOf: location),
      let receipt = try? JSONDecoder().decode(Self.self, from: data)
    else { return false }
    return receipt.version == 1 && receipt.complete
  }
  static func save() throws {
    try FileManager.default.createDirectory(
      at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(Self(version: 1, complete: true)).write(
      to: location, options: [.atomic, .completeFileProtection])
  }
}

@MainActor @Observable final class CallPermissions {
  enum Stage { case microphone, camera, ready }
  private(set) var stage: Stage
  private(set) var microphone: CaptureAccess
  private(set) var camera: CaptureAccess
  private(set) var complete: Bool
  private(set) var busy = false
  private(set) var error: String?
  private let read: @MainActor () -> CaptureAccess
  private let request: @MainActor () async -> Bool
  private let readCamera: @MainActor () -> CaptureAccess
  private let requestCamera: @MainActor () async -> Bool
  private let persist: @MainActor () throws -> Void

  init(
    read: @escaping @MainActor () -> CaptureAccess = CallPermissions.currentAccess,
    request: @escaping @MainActor () async -> Bool = {
      await withCheckedContinuation { continuation in
        AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
      }
    },
    readCamera: @escaping @MainActor () -> CaptureAccess = CallPermissions.currentCameraAccess,
    requestCamera: @escaping @MainActor () async -> Bool = {
      await AVCaptureDevice.requestAccess(for: .video)
    },
    completed: Bool? = nil,
    persist: @escaping @MainActor () throws -> Void = CallingSetupReceipt.save
  ) {
    self.read = read
    self.request = request
    self.persist = persist
    self.readCamera = readCamera
    self.requestCamera = requestCamera
    let initialAccess = read()
    let initialCamera = readCamera()
    microphone = initialAccess
    camera = initialCamera
    stage = initialAccess == .allowed ? (initialCamera == .allowed ? .ready : .camera) : .microphone
    complete =
      completed
      ?? (CallingSetupReceipt.completed()
        || (initialAccess == .allowed && initialCamera == .allowed))
  }
  static var testCompletionOverride: Bool? {
    #if DEBUG
      let environment = ProcessInfo.processInfo.environment
      if environment["MARGARET_TEST_CALLING_SETUP"] == "1",
        let raw = environment["MARGARET_AUTH_URL"], let url = URL(string: raw),
        ["localhost", "127.0.0.1"].contains(url.host ?? "") {
        return false
      }
    #endif
    return nil
  }
  static func currentAccess() -> CaptureAccess {
    switch AVAudioApplication.shared.recordPermission {
    case .undetermined: .notDetermined
    case .granted: .allowed
    case .denied: .denied
    @unknown default: .denied
    }
  }
  static func currentCameraAccess() -> CaptureAccess {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .notDetermined: .notDetermined
    case .authorized: .allowed
    case .denied, .restricted: .denied
    @unknown default: .denied
    }
  }
  func refresh() {
    microphone = read()
    camera = readCamera()
    if stage == .microphone, microphone == .allowed { advanceToCamera() }
    if stage == .camera, camera == .allowed { stage = .ready }
  }
  func advanceToCamera() { stage = camera == .allowed ? .ready : .camera }
  func enableCamera() async {
    guard !busy, camera == .notDetermined else { return }
    busy = true
    defer { busy = false }
    camera = await requestCamera() ? .allowed : .denied
    if camera == .allowed { stage = .ready }
  }
  func enableMicrophone() async {
    guard !busy, microphone == .notDetermined else { return }
    busy = true
    defer { busy = false }
    microphone = await request() ? .allowed : .denied
    if microphone == .allowed { advanceToCamera() }
  }
  func finish() {
    do {
      try persist()
      complete = true
    } catch {
      self.error = "This choice couldn’t be saved on this iPhone. You can still continue."
    }
  }
  func continueWithoutSaving() { complete = true }
}
