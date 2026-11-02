import Foundation

struct DocumentTemplateSpec: Codable, Equatable {
  var layout: String
  var accent: String
  var logoAssetId: String?
  var logoPosition: String
  var logoWidth: Int
  var bankPosition: String
  var photoLayout: String
  var footer: String
  static let standard = Self(
    layout: "classic", accent: "ink", logoPosition: "left", logoWidth: 96,
    bankPosition: "after_totals", photoLayout: "grid", footer: "")
  enum CodingKeys: String, CodingKey {
    case layout, accent, logoAssetId, logoPosition, logoWidth, bankPosition, photoLayout, footer
  }
  func encode(to encoder: any Encoder) throws {
    var box = encoder.container(keyedBy: CodingKeys.self)
    try box.encode(layout, forKey: .layout)
    try box.encode(accent, forKey: .accent)
    try box.encode(logoAssetId, forKey: .logoAssetId)
    try box.encode(logoPosition, forKey: .logoPosition)
    try box.encode(logoWidth, forKey: .logoWidth)
    try box.encode(bankPosition, forKey: .bankPosition)
    try box.encode(photoLayout, forKey: .photoLayout)
    try box.encode(footer, forKey: .footer)
  }
}
struct DocumentTemplate: Codable, Identifiable {
  let id: String
  let version: Int
  let baseId: String
  let customized: Bool
  let hash: String
  let spec: DocumentTemplateSpec
}
struct DocumentPreference: Decodable {
  let version: Int
  let confirmed: Bool
  let template: DocumentTemplate
}
struct TemplateVersion: Decodable, Identifiable {
  enum CodingKeys: String, CodingKey {
    case id, version
    case parentId = "parent_id"
    case contentHash = "content_hash"
    case createdBy = "created_by"
    case createdAt = "created_at"
  }
  let id: String
  let version: Int
  let parentId: String?
  let contentHash: String
  let createdBy: String
  let createdAt: String
}
struct TemplateEnvelope: Decodable {
  let preference: DocumentPreference
  let versions: [TemplateVersion]
}
struct TemplateProposal: Encodable {
  let operation: String
  let preferenceVersion: Int
  let changes: DocumentTemplateSpec
  var reset = false
}
struct DocumentAsset: Decodable {
  let id: String
  let hash: String
  let width: Int
  let height: Int
}
struct DocumentApproval: Encodable {
  let version: Int
  let contentHash: String
}
struct DocumentEdit: Encodable {
  let version: Int
  let contentHash: String
  let input: DocumentWrite
}
struct TemplateActivation: Encodable { let preferenceVersion: Int }
