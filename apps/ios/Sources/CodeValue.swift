import Foundation

enum CodeKind: String, Codable, CaseIterable, Sendable {
  case eircode, phone, county
  case dublinDistrict = "dublin_district"
  case text
  var title: String {
    switch self {
    case .eircode: "Eircode"
    case .phone: "Phone number"
    case .county: "County"
    case .dublinDistrict: "Dublin postal district"
    case .text: "Other details"
    }
  }
  var presets: [String] {
    switch self {
    case .county: IrishAddressPresets.counties
    case .dublinDistrict: IrishAddressPresets.dublinDistricts
    default: []
    }
  }
}
enum CodeValue {
  static func normalize(_ raw: String, kind: CodeKind) -> String? {
    guard !raw.isEmpty, raw.count <= 500, raw.utf8.count <= 2000 else { return nil }
    switch kind {
    case .eircode:
      guard let code = SpokenEircode.check(raw), SpokenEircode.prefix(code.eircode) != nil else {
        return nil
      }
      return code.eircode
    case .phone:
      guard let digits = SpokenDigits.parse(raw),
        (7...15).contains(digits.filter(\.isNumber).count),
        !digits.hasPrefix("+0")
      else { return nil }
      return digits
    case .county: return county(raw)
    case .dublinDistrict: return district(raw)
    case .text:
      let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      return value.isEmpty ? nil : value
    }
  }
  static func preview(_ raw: String, kind: CodeKind) -> String? {
    switch kind {
    case .eircode: return SpokenEircode.prefix(raw)
    case .phone: return SpokenDigits.parse(raw)
    default: return normalize(raw, kind: kind)
    }
  }
  private static func county(_ raw: String) -> String? {
    let name = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(
        of: "^(?:county\\s+|co[.]\\s*|co\\s+)", with: "", options: .regularExpression)
    if ["derry", "londonderry", "derry/londonderry"].contains(name) { return "Derry/Londonderry" }
    return IrishAddressPresets.counties.first { $0.lowercased() == name }
  }
  private static func district(_ raw: String) -> String? {
    if let code = SpokenEircode.prefix(raw), IrishAddressPresets.dublinDistricts.contains(code) {
      return code
    }
    var name = raw.lowercased().filter { $0.isLetter || $0.isNumber }
    if name.hasPrefix("dublin") { name.removeFirst(6) }
    let words = [
      "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
      "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
      "eighteen"
    ]
    if let index = words.firstIndex(of: name) { name = String(index + 1) }
    let aliases = [
      "twenty": "20", "twentytwo": "22", "twentyfour": "24",
      "sixw": "6w", "sixwest": "6w", "sixdoubleyou": "6w"
    ]
    name = aliases[name] ?? name
    let key =
      name == "6w"
      ? "D6W"
      : Int(name).flatMap { number -> String? in
        guard (1...24).contains(number) else { return nil }
        return "D" + (number < 10 ? "0" : "") + String(number)
      }
    return key.flatMap { IrishAddressPresets.dublinDistricts.contains($0) ? $0 : nil }
  }
}
