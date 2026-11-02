import UIKit

@MainActor final class WeatherArtworkCache {
  private struct ImageEntry { let savedAt: Date; let image: UIImage }
  private struct Pending { let id: UUID; let task: Task<WeatherArtwork, Error> }
  private let disk: WeatherDeviceCache
  private let fetch: (WeatherArtworkQuery) async throws -> WeatherArtwork
  private let now: () -> Date
  private var images: [WeatherArtworkQuery: ImageEntry] = [:]
  private var pending: [WeatherArtworkQuery: Pending] = [:]
  private var generation = UUID()
  init(
    disk: WeatherDeviceCache, now: @escaping () -> Date,
    fetch: @escaping (WeatherArtworkQuery) async throws -> WeatherArtwork
  ) {
    self.disk = disk
    self.now = now
    self.fetch = fetch
  }
  func image(for query: WeatherArtworkQuery) async throws -> UIImage {
    if let entry = images[query],
      (0..<WeatherDeviceCache.lifetime).contains(now().timeIntervalSince(entry.savedAt)) {
      return entry.image
    }
    if let entry = disk.artwork(for: query, now: now()),
      let image = try? entry.value.image(for: query) {
      remember(image, for: query, savedAt: entry.savedAt)
      return image
    }
    let request: Pending
    if let existing = pending[query] {
      request = existing
    } else {
      let epoch = generation
      request = Pending(id: UUID(), task: Task {
        let response = try await fetch(query)
        try Task.checkCancellation()
        guard generation == epoch else { throw CancellationError() }
        let image = try response.image(for: query)
        let received = now()
        remember(image, for: query, savedAt: received)
        disk.save(response, for: query, now: received)
        return response
      })
      pending[query] = request
    }
    defer { if pending[query]?.id == request.id { pending[query] = nil } }
    let response = try await request.task.value
    try Task.checkCancellation()
    return try response.image(for: query)
  }
  private func remember(_ image: UIImage, for query: WeatherArtworkQuery, savedAt: Date) {
    if images.count >= 32 { images.removeAll() }
    images[query] = ImageEntry(savedAt: savedAt, image: image)
  }
  func suspend() {
    generation = UUID()
    for request in pending.values { request.task.cancel() }
    pending.removeAll()
  }
  func cancel() {
    suspend()
    images.removeAll()
  }
}
