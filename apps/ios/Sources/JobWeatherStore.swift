import Foundation
import Observation
import UIKit

struct JobWeatherKey: Hashable {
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
  private let renderArtwork: (WeatherArtworkQuery) async throws -> WeatherArtwork
  private var artworkImages: [WeatherArtworkQuery: UIImage] = [:]
  private let gate = ForecastGate()
  private var tasks: [JobWeatherKey: Task<Void, Never>] = [:]
  init(
    lookup: WeatherLookup,
    artwork: @escaping (WeatherArtworkQuery) async throws -> WeatherArtwork = { _ in
      throw ForecastError.unavailable
    }
  ) {
    self.lookup = lookup
    renderArtwork = artwork
  }
  func artwork(_ query: WeatherArtworkQuery) async throws -> UIImage {
    if let image = artworkImages[query] { return image }
    let response = try await renderArtwork(query)
    try Task.checkCancellation()
    let image = try response.image(for: query)
    if artworkImages.count >= 24 { artworkImages.removeAll() }
    artworkImages[query] = image
    return image
  }
  func load(_ job: Job) async {
    let key = JobWeatherKey(job)
    guard let date = job.plannedDate,
      !job.site.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return }
    if let report = reports[key], isFresh(report),
      (job.plannedEnd ?? date.addingTimeInterval(900)) > lookup.now() { return }
    if let task = tasks[key] {
      await task.value
      return
    }
    // A changed customer, address or time cannot inherit this job's previous forecast.
    for old in tasks.keys.filter({ $0.id == key.id && $0 != key }) {
      tasks[old]?.cancel()
      tasks[old] = nil
    }
    reports = reports.filter { $0.key.id != key.id }
    errors = errors.filter { $0.key.id != key.id }
    loading.insert(key)
    let token = UUID()
    tokens[key] = token
    let task = Task {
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
      } catch is CancellationError {} catch {
        guard !Task.isCancelled, tokens[key] == token else { return }
        errors[key] =
          (error as? ForecastError)?.localizedDescription
          ?? ForecastError.unavailable.localizedDescription
      }
    }
    tasks[key] = task
    await task.value
  }
  private func isFresh(_ report: WeatherReport) -> Bool {
    report.complete && report.periods.allSatisfy { forecast in
      guard let expiry = JobDate.parse(forecast.expiresAt),
        let updated = JobDate.parse(forecast.updatedAt) else { return false }
      return expiry > lookup.now() && lookup.now().timeIntervalSince(updated) <= 18 * 3600
    }
  }
  /// Revalidate while the screen remains open, including when the job time passes.
  func refresh(_ job: Job) async {
    while !Task.isCancelled {
      await load(job)
      let now = lookup.now()
      if let end = job.plannedEnd ?? job.plannedDate?.addingTimeInterval(900), end <= now { return }
      let report = reports[JobWeatherKey(job)]
      let deadlines = (report?.periods.flatMap {
        [JobDate.parse($0.expiresAt), JobDate.parse($0.updatedAt)?.addingTimeInterval(18 * 3600)]
      } ?? []) + [job.plannedEnd ?? job.plannedDate?.addingTimeInterval(900)]
      let nextDeadline = deadlines.compactMap { $0 }.min()
      let delay = min(1800, max(30, nextDeadline?.timeIntervalSince(now) ?? 300))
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
  }
  func cancel() {
    artworkImages.removeAll()
    revision += 1
    for task in tasks.values { task.cancel() }
    tasks.removeAll()
    tokens.removeAll()
    loading.removeAll()
    reports.removeAll()
    errors.removeAll()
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
