import Foundation

/// Read every page; omission from one page never changes the reviewed destination.
@MainActor enum CallAttachmentEstimates {
  static func load(api: DocumentAPI, job: Job, pinnedID: String?) async throws -> [DocumentSummary] {
    var result: [DocumentSummary] = []
    var ids: Set<String> = []
    if let pinnedID {
      let document: CommercialDocument = try await api.request("api/documents/" + pinnedID)
      let context = document.snapshot.context
      guard document.id == pinnedID, document.status == "draft", document.snapshot.kind == "estimate",
        context.jobId == job.id, context.customerId == job.customerID,
        context.contextVersion == job.contextVersion else { throw DocumentFailure.changed }
      result.append(DocumentSummary(id: document.id, kind: "estimate", status: "draft", version: document.version,
        number: document.number, customerName: document.snapshot.customer.name, jobTitle: document.snapshot.jobTitle,
        total: document.snapshot.total, currency: document.snapshot.currency, createdAt: document.createdAt))
      ids.insert(document.id)
    }
    var cursor: String?
    var seen: Set<String> = []
    repeat {
      try Task.checkCancellation()
      var query = LearningSelection.job(job).query
      if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
      let page: Page = try await api.request("api/documents", query: query)
      for document in page.documents where document.kind == "estimate" && document.status == "draft" {
        if ids.insert(document.id).inserted { result.append(document) }
      }
      cursor = page.nextCursor
      if let cursor, !seen.insert(cursor).inserted { throw DocumentFailure.changed }
    } while cursor != nil
    return result
  }
  private struct Page: Decodable {
    let documents: [DocumentSummary]
    let nextCursor: String?
  }
}
