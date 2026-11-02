import AVFAudio
import Foundation
import WebRTC

@MainActor protocol CallTone: AnyObject {
  func start() async
  func stop() async
}

/// Locally generated ringback; no microphone input or provider audio is used.
enum RingbackWave {
  static let data: Data = {
    let rate = 11025
    let frames = rate * 3
    var result = Data()
    func text(_ value: String) { result.append(contentsOf: value.utf8) }
    func integer(_ value: UInt32, bytes: Int) {
      for index in 0..<bytes { result.append(UInt8(truncatingIfNeeded: value >> (8 * index))) }
    }
    text("RIFF")
    integer(UInt32(36 + frames * 2), bytes: 4)
    text("WAVEfmt ")
    integer(16, bytes: 4)
    integer(1, bytes: 2)
    integer(1, bytes: 2)
    integer(UInt32(rate), bytes: 4)
    integer(UInt32(rate * 2), bytes: 4)
    integer(2, bytes: 2)
    integer(16, bytes: 2)
    text("data")
    integer(UInt32(frames * 2), bytes: 4)
    for frame in 0..<frames {
      let time = Double(frame) / Double(rate)
      let pulse = time < 0.45 ? time : time - 0.6
      let sounding = (0..<0.45).contains(pulse)
      let envelope = sounding ? max(0, min(1, pulse / 0.015, (0.45 - pulse) / 0.015)) : 0
      let wave = (sin(2 * .pi * 440 * time) + sin(2 * .pi * 480 * time)) * 0.5
      let sample = Int16(wave * envelope * 0.16 * Double(Int16.max))
      integer(UInt32(UInt16(bitPattern: sample)), bytes: 2)
    }
    return result
  }()
}

private struct TonePlaybackResult: Sendable {
  let playing: Bool
  let failure: String?
  var duration: Double = 0
}

// Core Audio activation and teardown stay off the UI thread. Generation checks
// prevent queued work from restarting the tone after cancellation.
private actor TonePlayback {
  private var player: AVAudioPlayer?
  private var ownsAudio = false
  private var generation = 0
  func start(generation next: Int) -> TonePlaybackResult {
    guard next > generation, !Task.isCancelled else {
      return TonePlaybackResult(playing: false, failure: nil)
    }
    generation = next
    do {
      try activateAudio()
      guard !Task.isCancelled else {
        release()
        return TonePlaybackResult(playing: false, failure: nil)
      }
      let nextPlayer = try AVAudioPlayer(data: RingbackWave.data)
      nextPlayer.numberOfLoops = -1
      player = nextPlayer
      guard nextPlayer.play() else {
        release()
        return TonePlaybackResult(playing: false, failure: "Audio playback did not start")
      }
      return TonePlaybackResult(playing: true, failure: nil, duration: nextPlayer.duration)
    } catch {
      release()
      return TonePlaybackResult(playing: false, failure: error.localizedDescription)
    }
  }
  func stop(generation next: Int) {
    guard next >= generation else { return }
    generation = next
    release()
  }
  private func activateAudio() throws {
    let audio = RTCAudioSession.sharedInstance()
    audio.lockForConfiguration()
    defer { audio.unlockForConfiguration() }
    let configuration = RTCAudioSessionConfiguration()
    configuration.category = AVAudioSession.Category.playback.rawValue
    configuration.categoryOptions = []
    configuration.mode = AVAudioSession.Mode.default.rawValue
    try audio.setConfiguration(configuration, active: true)
    ownsAudio = true
  }
  private func release() {
    player?.stop()
    player = nil
    guard ownsAudio else { return }
    ownsAudio = false
    let audio = RTCAudioSession.sharedInstance()
    audio.lockForConfiguration()
    defer { audio.unlockForConfiguration() }
    try? audio.setActive(false)
  }
}

@MainActor final class NativeCallTone: CallTone {
  private let playback = TonePlayback()
  private var work: Task<TonePlaybackResult, Never>?
  private var generation = 0
  private(set) var isPlaying = false
  private(set) var failure: String?
  private(set) var duration: Double = 0
  func start() async {
    guard work == nil, AVAudioApplication.shared.recordPermission == .granted else { return }
    generation += 1
    let current = generation
    let task = Task { await playback.start(generation: current) }
    work = task
    let result = await task.value
    guard current == generation else { return }
    isPlaying = result.playing
    failure = result.failure
    duration = result.duration
  }
  func stop() async {
    generation += 1
    work?.cancel()
    work = nil
    let current = generation
    await playback.stop(generation: current)
    if current == generation { isPlaying = false }
  }
}
