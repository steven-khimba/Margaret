import CryptoKit
import Foundation

/// Disposable, protected files scoped to one account, business and service.
struct WeatherDeviceCache {
  static let lifetime: TimeInterval = 30 * 60
  struct Entry<Value: Codable>: Codable {
    let savedAt: Date
    let value: Value
    func isCurrent(at now: Date) -> Bool {
      (0..<WeatherDeviceCache.lifetime).contains(now.timeIntervalSince(savedAt))
    }
  }
  let directory: URL?
  static func location(service: String, user: String, business: String) -> URL? {
    guard !service.isEmpty, !user.isEmpty, !business.isEmpty else { return nil }
    let scope = [service, user, business].map { "\($0.utf8.count):\($0)" }.joined()
    return URL.cachesDirectory.appendingPathComponent("MargaretWeather", isDirectory: true)
      .appendingPathComponent(digest(Data(scope.utf8)), isDirectory: true)
  }
  func forecast(for key: JobWeatherKey, now: Date) -> Entry<WeatherReport>? {
    guard let entry: Entry<WeatherReport> = read(key, kind: "forecast", now: now),
      !entry.value.location.isEmpty, entry.value.location.count <= 500,
      entry.value.periods.count <= 25, entry.value.periods.allSatisfy(\.valid),
      entry.value.periods.allSatisfy({ $0.timeZone == key.timeZone })
    else { return nil }
    return entry
  }
  func save(_ report: WeatherReport, for key: JobWeatherKey, now: Date) {
    write(report, key: key, kind: "forecast", now: now)
  }
  func artwork(for query: WeatherArtworkQuery, now: Date) -> Entry<WeatherArtwork>? {
    read(query, kind: "artwork", now: now)
  }
  func save(_ artwork: WeatherArtwork, for query: WeatherArtworkQuery, now: Date) {
    write(artwork, key: query, kind: "artwork", now: now)
  }
  private func file<Key: Encodable>(_ key: Key, kind: String) throws -> URL? {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try directory?.appendingPathComponent(
      kind + "-" + Self.digest(encoder.encode(key)) + ".json")
  }
  private func read<Key: Encodable, Value: Codable>(
    _ key: Key, kind: String, now: Date
  ) -> Entry<Value>? {
    do {
      guard let file = try file(key, kind: kind),
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
        size <= 1_100_000 else { return nil }
      let bytes = try Data(contentsOf: file)
      guard bytes.count <= 1_100_000 else { return nil }
      let entry = try JSONDecoder().decode(Entry<Value>.self, from: bytes)
      return entry.isCurrent(at: now) ? entry : nil
    } catch { return nil }
  }
  private func write<Key: Encodable, Value: Codable>(
    _ value: Value, key: Key, kind: String, now: Date
  ) {
    do {
      guard var directory, let file = try file(key, kind: kind) else { return }
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: true,
        attributes: [.protectionKey: FileProtectionType.complete])
      var resources = URLResourceValues()
      resources.isExcludedFromBackup = true
      try directory.setResourceValues(resources)
      let bytes = try JSONEncoder().encode(Entry(savedAt: now, value: value))
      guard bytes.count <= 1_100_000 else { return }
      try bytes.write(to: file, options: [.atomic, .completeFileProtection])
      try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
      // Expired, disposable cache files are removed; fresh entries keep their full 30 minutes.
      for old in try FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
      where old.pathExtension == "json" {
        if let date = try old.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
          now.timeIntervalSince(date) >= Self.lifetime {
          try FileManager.default.removeItem(at: old)
        }
      }
    } catch {
      // Cache storage is optional. The in-memory entry still prevents repeat requests.
    }
  }
  private static func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
