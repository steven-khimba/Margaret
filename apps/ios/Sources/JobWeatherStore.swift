import Foundation
import Observation
import UIKit

struct JobWeatherKey: Hashable, Codable {
  let id: String
  let customer: String?
  let context: Int?
  let address: String
  let scheduledAt: String?
  let timeZone: String
  let durationMinutes: Int?
  init(_ job: Job) {
    id = job.id
    customer = job.customerID
    context = job.contextVersion
    address = job.site
    scheduledAt = job.scheduledAt
    timeZone = job.zone
    durationMinutes = job.durationMinutes
  }
}
@MainActor @Observable final class JobWeatherStore {
  private(set) var revision = 0
  private(set) var reports: [JobWeatherKey: WeatherReport] = [:]
  private(set) var errors: [JobWeatherKey: String] = [:]
  private(set) var loading: Set<JobWeatherKey> = []
  private var tokens: [JobWeatherKey: UUID] = [:]
  private let lookup: WeatherLookup
  private let deviceCache: WeatherDeviceCache
  private let artworkCache: WeatherArtworkCache
  private var nextFetch: [JobWeatherKey: Date] = [:]
  private let gate = ForecastGate()
  private var tasks: [JobWeatherKey: Task<Void, Never>] = [:]
  init(
    lookup: WeatherLookup,
    artwork: @escaping (WeatherArtworkQuery) async throws -> WeatherArtwork = { _ in
      throw ForecastError.unavailable
    },
    cacheDirectory: URL? = nil
  ) {
    self.lookup = lookup
    deviceCache = WeatherDeviceCache(directory: cacheDirectory)
    artworkCache = WeatherArtworkCache(disk: deviceCache, now: lookup.now, fetch: artwork)
  }
  func artwork(_ query: WeatherArtworkQuery) async throws -> UIImage {
    try await artworkCache.image(for: query)
  }
  func load(_ job: Job) async {
    guard !Task.isCancelled else { return }
    let key = JobWeatherKey(job)
    guard let date = job.plannedDate,
      !job.site.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return }
    discardOtherContexts(for: key)
    let now = lookup.now()
    guard (job.plannedEnd ?? date.addingTimeInterval(900)) > now else {
      removeEndedForecast(for: key)
      return
    }
    if let deadline = nextFetch[key], (0...WeatherDeviceCache.lifetime).contains(deadline.timeIntervalSince(now)),
      deadline > now { return }
    if let entry = deviceCache.forecast(for: key, now: now) {
      reports[key] = entry.value
      errors[key] = nil
      nextFetch[key] = entry.savedAt.addingTimeInterval(WeatherDeviceCache.lifetime)
      return
    }
    if let task = tasks[key] {
      await task.value
      return
    }
    errors[key] = nil
    loading.insert(key)
    let token = UUID()
    tokens[key] = token
    let task = Task { await fetch(job, key: key, token: token) }
    tasks[key] = task
    await task.value
  }
  private func discardOtherContexts(for key: JobWeatherKey) {
    // A changed customer, address or time cannot inherit this job's previous forecast.
    for old in tasks.keys.filter({ $0.id == key.id && $0 != key }) {
      tasks[old]?.cancel()
      tasks[old] = nil
      tokens[old] = nil
      loading.remove(old)
    }
    reports = reports.filter { $0.key.id != key.id || $0.key == key }
    errors = errors.filter { $0.key.id != key.id || $0.key == key }
    nextFetch = nextFetch.filter { $0.key.id != key.id || $0.key == key }
  }
  private func removeEndedForecast(for key: JobWeatherKey) {
    tasks[key]?.cancel()
    tasks[key] = nil
    tokens[key] = nil
    loading.remove(key)
    reports[key] = nil
    nextFetch[key] = nil
    errors[key] = ForecastError.past.localizedDescription
  }
  private func fetch(_ job: Job, key: JobWeatherKey, token: UUID) async {
    defer {
      if tokens[key] == token {
        loading.remove(key)
        tasks[key] = nil
        tokens[key] = nil
      }
    }
    do {
      let permit = try await gate.acquire()
      defer { gate.release(permit) }
      let report = try await lookup.window(for: job)
      guard !Task.isCancelled, tokens[key] == token else { return }
      reports[key] = report
      let received = lookup.now()
      nextFetch[key] = received.addingTimeInterval(WeatherDeviceCache.lifetime)
      deviceCache.save(report, for: key, now: received)
    } catch is CancellationError {} catch {
      guard !Task.isCancelled, tokens[key] == token else { return }
      reports[key] = nil
      nextFetch[key] = lookup.now().addingTimeInterval(WeatherDeviceCache.lifetime)
      errors[key] =
        (error as? ForecastError)?.localizedDescription
        ?? ForecastError.unavailable.localizedDescription
    }
  }
  /// Refresh once the device's 30-minute cache expires, or remove a finished job's weather.
  func refresh(_ job: Job) async {
    while !Task.isCancelled {
      await load(job)
      let now = lookup.now()
      if let end = job.plannedEnd ?? job.plannedDate?.addingTimeInterval(900), end <= now { return }
      let deadlines = [nextFetch[JobWeatherKey(job)], job.plannedEnd ?? job.plannedDate?.addingTimeInterval(900)]
      let nextDeadline = deadlines.compactMap { $0 }.min()
      let delay = max(1, min(
        WeatherDeviceCache.lifetime, nextDeadline?.timeIntervalSince(now) ?? WeatherDeviceCache.lifetime))
      do { try await Task.sleep(for: .seconds(delay)) } catch { return }
    }
  }
  func invalidate(jobID: String) {
    revision += 1
    for key in tasks.keys.filter({ $0.id == jobID }) {
      tasks[key]?.cancel()
      tasks[key] = nil
      tokens[key] = nil
      loading.remove(key)
    }
    reports = reports.filter { $0.key.id != jobID }
    errors = errors.filter { $0.key.id != jobID }
    nextFetch = nextFetch.filter { $0.key.id != jobID }
  }
  func suspend() {
    revision += 1
    artworkCache.suspend()
    for task in tasks.values { task.cancel() }
    tasks.removeAll()
    tokens.removeAll()
    loading.removeAll()
  }
  func cancel() {
    suspend()
    artworkCache.cancel()
    reports.removeAll()
    errors.removeAll()
    nextFetch.removeAll()
  }
}

/// A job list must not flood geocoding or the weather provider with parallel requests.
@MainActor private final class ForecastGate {
  private var active: Set<UUID> = []
  private var waiting: [(UUID, CheckedContinuation<UUID, Error>)] = []
  func acquire() async throws -> UUID {
    let id = UUID()
    return try await withTaskCancellationHandler {
      try Task.checkCancellation()
      return try await withCheckedThrowingContinuation { continuation in
        if active.count < 3 {
          active.insert(id)
          continuation.resume(returning: id)
        } else {
          waiting.append((id, continuation))
        }
      }
    } onCancel: {
      Task { @MainActor in self.cancel(id) }
    }
  }
  func release(_ id: UUID) {
    guard active.remove(id) != nil, !waiting.isEmpty else { return }
    let (next, continuation) = waiting.removeFirst()
    active.insert(next)
    continuation.resume(returning: next)
  }
  private func cancel(_ id: UUID) {
    guard let index = waiting.firstIndex(where: { $0.0 == id }) else { return }
    waiting.remove(at: index).1.resume(throwing: CancellationError())
  }
}
