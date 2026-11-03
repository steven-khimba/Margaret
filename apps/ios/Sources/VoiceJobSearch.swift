import Foundation

struct VoiceJobSearchRequest: Codable, Sendable {
  let terms: [String]
  let scheduledFrom: String?
  let scheduledBefore: String?
  let includeArchived: Bool
  let offset: Int
  var valid: Bool {
    terms.count <= 8
      && terms.allSatisfy {
        !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf16.count <= 80
      }
      && offset >= 0 && offset <= 9_007_199_254_740_991
      && (scheduledFrom.map { $0.utf16.count <= 80 && JobDate.parse($0) != nil } ?? true)
      && (scheduledBefore.map { $0.utf16.count <= 80 && JobDate.parse($0) != nil } ?? true)
      && orderedDates
  }
  private var orderedDates: Bool {
    guard let from = scheduledFrom.flatMap(JobDate.parse),
      let before = scheduledBefore.flatMap(JobDate.parse)
    else { return true }
    return from < before
  }
  // Keep nullable search bounds explicit on the strict HTTP boundary.
  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(terms, forKey: .terms)
    try container.encode(scheduledFrom, forKey: .scheduledFrom)
    try container.encode(scheduledBefore, forKey: .scheduledBefore)
    try container.encode(includeArchived, forKey: .includeArchived)
    try container.encode(offset, forKey: .offset)
  }
}
struct VoiceJobSearchRecord: Codable, Sendable {
  let id: String
  let customerID: String
  let contextVersion: Int
  let title: String
  let customer: String
  let site: String
  let trade: String
  let status: String
  let scheduledAt: String?
  let timeZone: String
  let durationMinutes: Int?
  let archivedAt: String?
  let noteExcerpts: [String]
  enum CodingKeys: String, CodingKey {
    case id, title, customer, site, trade, status, noteExcerpts
    case customerID = "customer_id"
    case contextVersion = "context_version"
    case scheduledAt = "scheduled_at"
    case timeZone = "time_zone"
    case durationMinutes = "duration_minutes"
    case archivedAt = "archived_at"
  }
}
struct VoiceJobSearchResult: Codable, Sendable {
  var jobs: [VoiceJobSearchRecord]
  let total: Int
  var nextOffset: Int?
  let dateBasis: String
  let terms: [String]
  let scheduledFrom: String?
  let scheduledBefore: String?
  let includeArchived: Bool
  let offset: Int
}
struct VoiceJobSearchCall: Sendable {
  let id: String
  let request: VoiceJobSearchRequest?
}
@MainActor final class VoiceJobSearchCoordinator {
  private let api: VoiceAPI
  private let transport: any VoiceTransport
  private var task: Task<Void, Never>?
  private var closed = false
  private var seen: Set<String> = []
  private var attempts = 0
  init(api: VoiceAPI, transport: any VoiceTransport) {
    self.api = api
    self.transport = transport
  }
  func receive(_ call: VoiceJobSearchCall) {
    guard !closed, seen.insert(call.id).inserted else { return }
    guard let request = call.request, request.valid else {
      reply(call, status: "clarify_job_search")
      return
    }
    guard task == nil else {
      reply(call, status: "job_search_busy")
      return
    }
    guard attempts < 20 else {
      reply(call, status: "job_search_limit_reached")
      return
    }
    attempts += 1
    task = Task {
      defer { task = nil }
      do {
        let result = try await api.searchJobs(request)
        guard !closed, !Task.isCancelled else { return }
        reply(call, status: "job_search_results", result: result)
      } catch is CancellationError {} catch {
        guard !closed, !Task.isCancelled else { return }
        reply(call, status: "job_search_unavailable")
      }
    }
  }
  func close() {
    closed = true
    task?.cancel()
    task = nil
    seen.removeAll()
  }
  private func reply(
    _ call: VoiceJobSearchCall, status: String, result: VoiceJobSearchResult? = nil
  ) {
    guard !closed else { return }
    do {
      try transport.toolResult(
        callID: call.id,
        output: boundedJobSearchOutput(callID: call.id, status: status, result: result))
    } catch { transport.onEvent?(.failed) }
  }
}
extension VoiceWireEvent {
  var jobSearchCall: VoiceJobSearchCall? {
    guard type == "response.event", event?.type == "response.output_item.done",
      let item = event?.item, item.type == "function_call", item.name == "search_jobs",
      let id = item.callID, !id.isEmpty, id.count <= 256
    else { return nil }
    let request: VoiceJobSearchRequest?
    if let arguments = item.arguments, arguments.utf8.count <= 4096 {
      request = try? JSONDecoder().decode(VoiceJobSearchRequest.self, from: Data(arguments.utf8))
    } else {
      request = nil
    }
    return VoiceJobSearchCall(id: id, request: request)
  }
}

func boundedJobSearchOutput(
  callID: String, status: String, result: VoiceJobSearchResult?
) throws -> VoiceToolOutput {
  var output = VoiceToolOutput(status: status, jobSearch: result)
  while try VoiceToolResult.encoded(callID: callID, output: output).count > 32768 {
    guard var page = output.jobSearch, page.jobs.count > 1 else {
      return VoiceToolOutput(status: "job_search_unavailable")
    }
    page.jobs.removeLast()
    let next = page.offset + page.jobs.count
    page.nextOffset = next < page.total ? next : nil
    output.jobSearch = page
  }
  return output
}
