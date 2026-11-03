import Foundation

struct Job: Codable, Identifiable, Sendable, Hashable {
  let id: String
  let title: String
  let customer: String
  let site: String
  let status: String
  var customerID: String?
  var contextVersion: Int?
  var version: Int?
  var scheduledAt: String?
  var timeZone: String?
  var durationMinutes: Int?
  var archivedAt: String?
  var isArchived: Bool { archivedAt != nil }
  var plannedEnd: Date? {
    guard let date = plannedDate, let durationMinutes, (1...1440).contains(durationMinutes) else {
      return nil
    }
    return date.addingTimeInterval(Double(durationMinutes) * 60)
  }
  var plannedLabel: String? {
    guard let date = plannedDate else { return nil }
    let start = JobDate.label(date, zone: zone)
    guard let end = plannedEnd else { return start }
    let formatter = DateFormatter()
    formatter.timeZone = TimeZone(identifier: zone)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
    formatter.dateFormat = calendar.isDate(date, inSameDayAs: end) ? "HH:mm" : "d MMM HH:mm"
    return start + " – " + formatter.string(from: end)
  }
  var plannedDate: Date? { JobDate.parse(scheduledAt) }
  var zone: String { timeZone ?? "Europe/Dublin" }
  enum CodingKeys: String, CodingKey {
    case id, title, customer, site, status, version
    case scheduledAt = "scheduled_at"
    case timeZone = "time_zone"
    case durationMinutes = "duration_minutes"
    case customerID = "customer_id"
    case contextVersion = "context_version"
    case archivedAt = "archived_at"
  }
}
struct SiteNote: Codable, Identifiable, Sendable {
  let id: String
  let body: String
  var createdAt: String?
  var attachments: [NoteFile]?
  enum CodingKeys: String, CodingKey {
    case id, body, attachments
    case createdAt = "created_at"
  }
  var savedDate: Date? {
    guard let createdAt else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: createdAt) { return date }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: createdAt)
  }
}
struct PilotSnapshot: Codable, Sendable {
  var version = 1
  var jobs: [Job] = []
  var notes: [String: [SiteNote]] = [:]
}
enum PilotError: LocalizedError {
  case invalidField(String)
  case jobUnavailable
  case unsupportedVersion
  var errorDescription: String? {
    switch self {
    case .invalidField(let field): "Check the \(field) and try again."
    case .jobUnavailable: "This job is unavailable. Go back and refresh the job list."
    case .unsupportedVersion:
      "These records need a newer version of Margaret. Your saved data has not been changed."
    }
  }
}
actor PilotRepository {
  typealias Write = @Sendable (Data, URL, Data.WritingOptions) throws -> Void
  private let fileURL: URL
  private let write: Write
  init(
    fileURL: URL = URL.applicationSupportDirectory.appending(path: "margaret-pilot.json"),
    write: @escaping Write = { data, url, options in try data.write(to: url, options: options) }
  ) {
    self.fileURL = fileURL
    self.write = write
  }
  func load() throws -> PilotSnapshot {
    let data: Data
    do { data = try Data(contentsOf: fileURL) } catch CocoaError.fileReadNoSuchFile {
      return PilotSnapshot()
    }
    let snapshot = try JSONDecoder().decode(PilotSnapshot.self, from: data)
    guard snapshot.version == 1 else { throw PilotError.unsupportedVersion }
    return snapshot
  }
  func createEnquiry(customer: String, title: String, site: String) throws {
    let job = Job(
      id: UUID().uuidString,
      title: try Self.field(title, name: "work requested", max: 200),
      customer: try Self.field(customer, name: "customer", max: 160),
      site: try Self.field(site, name: "site address", max: 500, required: false), status: "enquiry"
    )
    var snapshot = try load()
    snapshot.jobs.insert(job, at: 0)
    try save(snapshot)
  }
  func notes(jobID: String) throws -> [SiteNote] {
    let snapshot = try load()
    guard snapshot.jobs.contains(where: { $0.id == jobID }) else { throw PilotError.jobUnavailable }
    return snapshot.notes[jobID] ?? []
  }
  func addNote(jobID: String, text: String) throws {
    let body = try Self.field(text, name: "site note", max: 10_000)
    var snapshot = try load()
    guard snapshot.jobs.contains(where: { $0.id == jobID }) else { throw PilotError.jobUnavailable }
    snapshot.notes[jobID, default: []].append(SiteNote(id: UUID().uuidString, body: body))
    try save(snapshot)
  }
  private func save(_ snapshot: PilotSnapshot) throws {
    try FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try write(JSONEncoder().encode(snapshot), fileURL, [.atomic, .completeFileProtection])
  }
  private static func field(_ value: String, name: String, max: Int, required: Bool = true) throws
    -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count <= max, !required || !trimmed.isEmpty else {
      throw PilotError.invalidField(name)
    }
    return trimmed
  }
}
