import Foundation

struct DocumentContext: Codable, Equatable {
  let jobId: String
  let customerId: String
  let contextVersion: Int
  let jobVersion: Int
  init(job: Job) throws {
    guard let customer = job.customerID, let context = job.contextVersion, let version = job.version
    else {
      throw PilotError.jobUnavailable
    }
    jobId = job.id
    customerId = customer
    contextVersion = context
    jobVersion = version
  }
}
struct DocumentProfile: Codable {
  var version: Int
  var legalName: String
  var address: String
  var contact: String
  var vatStatus: String
  var vatNumber: String
  var defaultTaxBps: Int
  var paymentDetails: String
  var displayEmail: String?
  var phone: String?
  var terms: String?
  var canAddVAT: Bool { vatStatus == "registered" && defaultTaxBps > 0 }
  var displayContact: String {
    [displayEmail ?? "", phone ?? "", contact].filter { !$0.isEmpty }.joined(separator: "\n")
  }
  func preparedForSave(rate: String) throws -> Self {
    var result = self
    result.legalName = legalName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !result.legalName.isEmpty else { throw PilotError.invalidField("business name") }
    result.displayEmail = (displayEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if let email = result.displayEmail, !email.isEmpty,
      email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) == nil {
      throw PilotError.invalidField("display email")
    }
    result.phone = (phone ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    result.terms = (terms ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    result.defaultTaxBps = vatStatus == "registered" ? try DocumentDisplay.taxRate(rate) : 0
    return result
  }
}
struct DocumentLineInput: Codable, Identifiable, Equatable {
  var id: UUID = UUID()
  var description = ""
  var quantity = "1"
  var unitPrice = ""
  var taxBps: Int?
  var rateText: String?
  enum CodingKeys: String, CodingKey { case description, quantity, unitPrice, taxBps }
  func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(description, forKey: .description)
    try values.encode(quantity, forKey: .quantity)
    try values.encode(unitPrice, forKey: .unitPrice)
    let rate: Int?
    if let rateText {
      rate = rateText.isEmpty ? nil : try DocumentDisplay.taxRate(rateText)
    } else {
      rate = taxBps
    }
    try values.encode(rate, forKey: .taxBps)
  }
}
struct DocumentPhotoInput: Codable, Identifiable, Equatable {
  let id: String
  var caption: String
}
struct DocumentWrite: Encodable {
  var operation = UUID().uuidString.lowercased()
  var sourceDocumentId: String?
  var kind = "estimate"
  let context: DocumentContext
  var profileVersion: Int
  var issueDate = DocumentDisplay.today
  var supplyDate: String?
  var dueDate: String?
  var billToAddress = ""
  var customerVatNumber = ""
  var workDescription = ""
  var notes = ""
  var lines = [DocumentLineInput()]
  var photos: [DocumentPhotoInput] = []
  var attachments: [DocumentAttachmentInput]?
  var attachmentNames: [String: String] = [:]
  var templateId: String?
  enum CodingKeys: String, CodingKey {
    case operation, sourceDocumentId, kind, context, profileVersion, issueDate, supplyDate, dueDate
    case billToAddress, customerVatNumber, workDescription, notes, lines, photos, templateId, attachments
  }
  func encode(to encoder: any Encoder) throws {
    var box = encoder.container(keyedBy: CodingKeys.self)
    try encodeRequired(to: &box)
    try box.encode(sourceDocumentId, forKey: .sourceDocumentId)
    try box.encode(supplyDate, forKey: .supplyDate)
    try box.encode(dueDate, forKey: .dueDate)
    try box.encode(templateId, forKey: .templateId)
    try box.encodeIfPresent(attachments, forKey: .attachments)
  }
  private func encodeRequired(to box: inout KeyedEncodingContainer<CodingKeys>) throws {
    try box.encode(operation, forKey: .operation)
    try box.encode(kind, forKey: .kind)
    try box.encode(context, forKey: .context)
    try box.encode(profileVersion, forKey: .profileVersion)
    try box.encode(issueDate, forKey: .issueDate)
    try box.encode(billToAddress, forKey: .billToAddress)
    try box.encode(customerVatNumber, forKey: .customerVatNumber)
    try box.encode(workDescription, forKey: .workDescription)
    try box.encode(notes, forKey: .notes)
    try box.encode(lines, forKey: .lines)
    try box.encode(photos, forKey: .photos)
  }
}
struct CommercialLine: Decodable {
  let description: String
  let quantityMilli: Int
  let unitMinor: Int
  let taxBps: Int
  let net: Int
  let tax: Int
}
struct CommercialPhoto: Decodable, Identifiable {
  let id: String
  let hash: String
  let caption: String
  let width: Int
  let height: Int
}
struct CommercialCustomer: Decodable {
  let id: String
  let version: Int
  let name: String
  let address: String
  let vatNumber: String
}
struct CommercialSnapshot: Decodable {
  let kind: String
  let context: DocumentContext
  let seller: DocumentProfile
  let customer: CommercialCustomer
  let jobTitle: String
  let jobSite: String
  let currency: String
  let country: String
  let issueDate: String
  let supplyDate: String?
  let dueDate: String?
  let workDescription: String
  let notes: String
  let lines: [CommercialLine]
  let photos: [CommercialPhoto]
  var attachments: [CommercialAttachment]?
  let template: DocumentTemplate
  let net: Int
  let tax: Int
  let total: Int
  let sourceDocumentId: String?
  let sourceNumber: String?
}
struct CommercialDocument: Decodable, Identifiable {
  let id: String
  let version: Int
  let status: String
  let contentHash: String
  let snapshot: CommercialSnapshot
  let createdAt: String
  let number: String?
  let approvedAt: String?
  let approvedBy: String?
  let pdfHash: String?
  let templateConfirmed: Bool
  let credited: Bool
}
struct DocumentSummary: Decodable, Identifiable {
  enum CodingKeys: String, CodingKey {
    case id, kind, status, version, number, total, currency
    case customerName = "customer_name"
    case jobTitle = "job_title"
    case createdAt = "created_at"
  }
  let id: String
  let kind: String
  let status: String
  let version: Int
  let number: String?
  let customerName: String
  let jobTitle: String
  let total: Int
  let currency: String
  var createdAt: String?
}
struct DocumentHistory: Decodable {
  enum CodingKeys: String, CodingKey {
    case version
    case contentHash = "content_hash"
    case createdBy = "created_by"
    case createdAt = "created_at"
  }
  let version: Int
  let contentHash: String
  let createdBy: String
  let createdAt: String
}
enum DocumentDisplay {
  static func taxRate(_ value: String) throws -> Int {
    guard value.range(of: #"^\d{1,3}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
      let rate = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")),
      rate >= 0, rate <= 100
    else { throw PilotError.invalidField("VAT rate") }
    return NSDecimalNumber(decimal: rate * 100).intValue
  }
  static var today: String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "Europe/Dublin")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: Date())
  }
  static func title(_ kind: String) -> String {
    switch kind {
    case "quote": "Quotation"
    case "credit_note": "Credit note"
    default: kind.capitalized
    }
  }
  static func money(_ minor: Int, currency: String) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = currency
    return formatter.string(from: NSDecimalNumber(value: minor).dividing(by: 100)) ?? "—"
  }
  static func decimal(_ integer: Int, places: Int) -> String {
    let scale = places == 3 ? 1000 : 100
    return "\(integer / scale)."
      + String(repeating: "0", count: places - String(integer % scale).count)
      + String(integer % scale)
  }
}
