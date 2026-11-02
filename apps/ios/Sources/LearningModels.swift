import Foundation
import Observation

struct LearningSelection: Codable, Equatable, Hashable {
  var customerId: String?
  var jobId: String?
  var contextVersion: Int?
  static func job(_ job: Job) -> LearningSelection {
    LearningSelection(customerId: job.customerID, jobId: job.id, contextVersion: job.contextVersion)
  }
  var query: [URLQueryItem] {
    var items: [URLQueryItem] = []
    if let jobId { items.append(URLQueryItem(name: "jobId", value: jobId)) }
    if let customerId { items.append(URLQueryItem(name: "customerId", value: customerId)) }
    if let contextVersion {
      items.append(URLQueryItem(name: "contextVersion", value: String(contextVersion)))
    }
    return items
  }
}
struct CustomerRecord: Codable, Identifiable {
  let id: String
  let name: String
  let email: String
  let site: String
  var phone: String?
  var version: Int?
  private var location: String {
    site.isEmpty ? (email.isEmpty ? String(id.prefix(8)) : email) : site
  }
  var label: String { "\(name) · \(location) · \(id.suffix(6))" }
}
struct LearnedMemory: Decodable, Identifiable {
  let id: String
  let body: String
  let status: String
  let version: Int
  let source: String?
  let evidenceCount: Int
  enum CodingKeys: String, CodingKey {
    case id, body, status, version, source
    case evidenceCount = "evidence_count"
  }
  var statusLabel: String {
    switch status {
    case "review": "Needs review"
    case "confirmed": "Confirmed"
    default: "Learned"
    }
  }
}
struct LearningSettings: Decodable {
  let enabled: Int
  let generation: Int
  let available: Bool
  let used: Int
  let cap: Int
  let mode: String?
}
struct LearningSource: Decodable, Identifiable {
  let id: String
  let body: String
}
struct LearningOK: Decodable {
  let success: Bool?
  enum CodingKeys: String, CodingKey { case success = "ok" }
}
struct ConversationSummary: Decodable, Identifiable {
  let id: String
  let channel: String
  let complete: Int
  let historical: Int
  let version: Int
}
struct ConversationItem: Decodable, Identifiable {
  let id: String
  let speaker: String
  let body: String
}
struct ConversationDetail: Decodable {
  let historical: Int
  let channel: String
  let id: String
  let version: Int
  let excluded: Int
  let items: [ConversationItem]
}
struct LearningReply: Decodable {
  let text: String
  let conversationId: String
}
struct DraftContext: Decodable {
  let customerId: String?
  let contextVersion: Int
}
struct SuggestedDraft: Decodable {
  let text: String
  let context: DraftContext
}
private struct MemoryEnvelope: Decodable { let memories: [LearnedMemory] }
private struct LearningToggle: Encodable {
  let enabled: Bool
  let generation: Int
}
private struct MemoryReview: Encodable {
  let version: Int
  let action: String
  var body: String?
}
private struct ManualMemory: Encodable {
  let body: String
  let context: LearningSelection
  let kind = "preference"
  let confirmed = true
}
@MainActor @Observable final class LearningStore {
  let session: AuthSession
  var customers: [CustomerRecord] = []
  var memories: [LearnedMemory] = []
  var settings: LearningSettings?
  var sources: [LearningSource] = []
  var error: String?
  var busy = false
  init(session: AuthSession) { self.session = session }
  func load(_ context: LearningSelection) async {
    await perform {
      async let customers: [CustomerRecord] = self.session.request("api/customers")
      async let settings: LearningSettings = self.session.request("api/learning/settings")
      async let envelope: MemoryEnvelope = self.session.request(
        "api/learning/memories", query: context.query)
      self.customers = try await customers
      self.settings = try await settings
      self.memories = try await envelope.memories
    }
  }
  func toggle(_ context: LearningSelection) async {
    guard let settings else { return }
    await perform {
      let _: LearningToggleResult = try await self.session.request(
        "api/learning/settings", method: "PATCH",
        body: LearningToggle(enabled: settings.enabled == 0, generation: settings.generation))
    }
    if error == nil { await load(context) }
  }
  func remember(_ body: String, context: LearningSelection) async {
    await perform {
      let _: LearnedMemory = try await self.session.request(
        "api/memories", method: "POST", body: ManualMemory(body: body, context: context))
    }
    if error == nil { await load(context) }
  }
  func review(
    _ memory: LearnedMemory, action: String, body: String? = nil, context: LearningSelection
  ) async {
    await perform {
      let _: LearningOK = try await self.session.request(
        "api/learning/memories/\(memory.id)", method: "PATCH",
        body: MemoryReview(version: memory.version, action: action, body: body))
    }
    if error == nil { await load(context) }
  }
  func forget(_ memory: LearnedMemory, context: LearningSelection) async {
    await perform {
      let _: LearningOK = try await self.session.request(
        "api/memories/\(memory.id)", method: "DELETE")
      self.sources = []
    }
    if error == nil { await load(context) }
  }
  func explain(_ memory: LearnedMemory) async {
    await perform {
      self.sources = try await self.session.request("api/learning/memories/\(memory.id)/sources")
    }
  }
  private func perform(_ action: () async throws -> Void) async {
    guard !busy else { return }
    busy = true
    error = nil
    defer { busy = false }
    do { try await action() } catch is CancellationError {} catch {
      self.error = error.localizedDescription
    }
  }
}
private struct LearningToggleResult: Decodable {
  let enabled: Int
  let generation: Int
}
