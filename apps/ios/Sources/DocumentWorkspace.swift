import Foundation
import Observation

@MainActor @Observable final class DocumentWorkspace {
  let api: DocumentAPI
  let owner: Bool
  var documents: [DocumentSummary] = []
  var profile: DocumentProfile?
  var preference: DocumentPreference?
  var versions: [TemplateVersion] = []
  var error: String?
  var busy = false
  var nextCursor: String?
  private(set) var selection = LearningSelection()
  private var generation = 0
  init(api: DocumentAPI, owner: Bool) {
    self.api = api
    self.owner = owner
  }
  func settings() async throws {
    profile = try await api.request("api/document-profile")
    let result: TemplateEnvelope = try await api.request("api/document-templates")
    preference = result.preference
    versions = result.versions
  }
  func load(job: Job?, more: Bool = false) async {
    let expected = job.map(LearningSelection.job) ?? LearningSelection()
    if more && (busy || selection != expected) { return }
    generation += 1
    let started = generation
    busy = true
    error = nil
    if selection != expected {
      documents = []
      nextCursor = nil
    }
    selection = expected
    defer { if generation == started { busy = false } }
    do {
      let query = try listQuery(job: job, more: more)
      let result: DocumentListEnvelope = try await api.request("api/documents", query: query)
      guard generation == started, !Task.isCancelled else { return }
      documents = more ? documents + result.documents : result.documents
      nextCursor = result.nextCursor
      try await settings()
    } catch is CancellationError {} catch {
      if generation == started { self.error = error.localizedDescription }
    }
  }
  private func listQuery(job: Job?, more: Bool) throws -> [URLQueryItem] {
    var query: [URLQueryItem] = []
    if let job {
      let context = try DocumentContext(job: job)
      query = [
        URLQueryItem(name: "jobId", value: context.jobId),
        URLQueryItem(name: "customerId", value: context.customerId),
        URLQueryItem(name: "contextVersion", value: String(context.contextVersion))
      ]
    }
    if more, let nextCursor { query.append(URLQueryItem(name: "cursor", value: nextCursor)) }
    return query
  }
  func save(_ input: DocumentWrite, editing: CommercialDocument?) async throws -> CommercialDocument {
    if let editing {
      return try await api.request(
        "api/documents/\(editing.id)", method: "PATCH",
        body: DocumentEdit(version: editing.version, contentHash: editing.contentHash, input: input)
      )
    }
    return try await api.request("api/documents", method: "POST", body: input)
  }
}
private struct DocumentListEnvelope: Decodable {
  let documents: [DocumentSummary]
  let nextCursor: String?
}
extension DocumentWrite {
  init(context: DocumentContext, profile: DocumentProfile, notes: String = "") {
    self.init(context: context, profileVersion: profile.version)
    let terms = profile.terms ?? ""
    self.notes =
      notes == terms ? notes : [notes, terms].filter { !$0.isEmpty }.joined(separator: "\n\n")
  }
  init(document: CommercialDocument, profile: DocumentProfile, context: DocumentContext) {
    let snapshot = document.snapshot
    self.context = context
    profileVersion = profile.version
    sourceDocumentId = snapshot.sourceDocumentId
    kind = snapshot.kind
    issueDate = snapshot.issueDate
    supplyDate = snapshot.supplyDate
    dueDate = snapshot.dueDate
    billToAddress = snapshot.customer.address
    customerVatNumber = snapshot.customer.vatNumber
    workDescription = snapshot.workDescription
    notes = snapshot.notes
    lines = snapshot.lines.map {
      DocumentLineInput(
        description: $0.description, quantity: DocumentDisplay.decimal($0.quantityMilli, places: 3),
        unitPrice: DocumentDisplay.decimal($0.unitMinor, places: 2), taxBps: $0.taxBps)
    }
    attachments = snapshot.attachments?.map(\.input)
    attachmentNames = Dictionary((snapshot.attachments ?? []).map { ($0.fileId, $0.name) },
      uniquingKeysWith: { first, _ in first })
    photos = snapshot.photos.map { DocumentPhotoInput(id: $0.id, caption: $0.caption) }
    templateId = snapshot.template.id
  }
}
