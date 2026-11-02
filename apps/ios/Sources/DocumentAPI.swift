import CryptoKit
import Foundation
import PDFKit

/// One authenticated business, captured before a sheet opens. A response from an old
/// account is rejected before it can update the next account's interface.
@MainActor struct DocumentAPI {
  let raw: (String, String, Data?, String, [URLQueryItem]) async throws -> Data
  func request<T: Decodable>(
    _ path: String, method: String = "GET", body: (any Encodable)? = nil,
    query: [URLQueryItem] = []
  ) async throws -> T {
    let data = try await raw(
      path, method, try body.map { try JSONEncoder().encode($0) },
      "application/json", query)
    return try JSONDecoder().decode(T.self, from: data)
  }
  func upload(_ data: Data, purpose: String, context: DocumentContext?, operation: String)
    async throws
    -> DocumentAsset {
    var query = [
      URLQueryItem(name: "operation", value: operation),
      URLQueryItem(name: "purpose", value: purpose)
    ]
    if let context {
      query += [
        URLQueryItem(name: "jobId", value: context.jobId),
        URLQueryItem(name: "customerId", value: context.customerId),
        URLQueryItem(name: "contextVersion", value: String(context.contextVersion)),
        URLQueryItem(name: "jobVersion", value: String(context.jobVersion))
      ]
    }
    let result = try await raw("api/document-assets", "POST", data, "image/jpeg", query)
    return try JSONDecoder().decode(DocumentAsset.self, from: result)
  }
  func pdf(_ path: String, hash: String? = nil, query: [URLQueryItem] = []) async throws -> Data {
    let data = try await raw(path, "GET", nil, "application/pdf", query)
    guard data.count <= 1_250_000, data.starts(with: Data("%PDF-".utf8)),
      let document = PDFDocument(data: data), document.pageCount > 0
    else {
      throw DocumentFailure.invalidPDF
    }
    if let hash {
      let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
      guard actual == hash else { throw DocumentFailure.invalidPDF }
    }
    return data
  }
}
enum DocumentFailure: LocalizedError {
  case invalidPDF, invalidPhoto, incomplete, changed, owner
  var errorDescription: String? {
    switch self {
    case .invalidPDF: "The PDF could not be verified. Reopen the document and try again."
    case .invalidPhoto: "Choose a photo that can be opened on this iPhone."
    case .incomplete:
      "Add a description, quantity and unit price for every line. Use a decimal point for prices."
    case .changed: "This job or document changed. Close this screen and reopen it before saving."
    case .owner: "The business owner must confirm the style and approve this document."
    }
  }
}

struct DocumentServiceFailure: LocalizedError {
  let status: Int
  let message: String
  var errorDescription: String? { message }
}
