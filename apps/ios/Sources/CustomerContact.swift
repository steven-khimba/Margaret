import Foundation

enum CustomerContact {
  static func phone(_ value: String) -> String? {
    guard value.range(of: #"^\+[1-9][0-9]{6,14}\z"#, options: .regularExpression) != nil else { return nil }
    return value
  }
  static func call(_ value: String) -> URL? {
    phone(value).flatMap { URL(string: "tel:" + $0) }
  }
  static func whatsapp(_ value: String) -> URL? {
    phone(value).flatMap { URL(string: "https://wa.me/" + $0.dropFirst()) }
  }
  static func directions(_ address: String) -> URL? {
    let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !address.isEmpty, address.count <= 500 else { return nil }
    var url = URLComponents()
    url.scheme = "geo-navigation"
    url.host = ""
    url.path = "/directions"
    url.queryItems = [URLQueryItem(name: "destination", value: address)]
    return url.url
  }
}

struct CustomerDraft: Codable, Equatable {
  var name: String
  var email: String
  var phone: String
  var site: String
  let version: Int
  init(_ customer: CustomerRecord) {
    name = customer.name
    email = customer.email
    phone = customer.phone ?? ""
    site = customer.site
    version = customer.version ?? 0
  }
  var validation: String? {
    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 160 {
      return "Enter the customer’s name, up to 160 characters."
    }
    if !email.isEmpty && email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) == nil {
      return "Check the email address, or leave it empty."
    }
    if !phone.isEmpty {
      let digits = phone.filter { $0.isASCII && $0.isNumber }
      if phone.count > 50 || !(7...15).contains(digits.count)
        || phone.range(of: #"^[+0-9 ().-]+$"#, options: .regularExpression) == nil
        || !(phone.hasPrefix("+") || phone.hasPrefix("0")) {
        return "Enter a full phone number, including its area or country code."
      }
    }
    if site.count > 500 { return "Keep the customer address within 500 characters." }
    return nil
  }
}
