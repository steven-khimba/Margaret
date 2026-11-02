import Foundation

struct CheckedEircode: Sendable, Equatable {
  let eircode: String
  var readBack: String {
    let characters = eircode.filter { !$0.isWhitespace }.map { String($0) }
    let start = characters.prefix(3).map(Self.spelling).joined(separator: ", ")
    let end = characters.dropFirst(3).map(Self.spelling).joined(separator: ", ")
    return end.isEmpty ? start : start + "; " + end
  }
  private static func spelling(_ character: String) -> String {
    let digits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
    if let number = Int(character), digits.indices.contains(number) { return digits[number] }
    let names = [
      "A": "Alpha", "C": "Charlie", "D": "Delta", "E": "Echo", "F": "Foxtrot", "H": "Hotel",
      "K": "Kilo", "N": "November", "P": "Papa", "R": "Romeo", "T": "Tango", "V": "Victor",
      "W": "Whiskey", "X": "X-ray", "Y": "Yankee"
    ]
    return character + " for " + (names[character] ?? character)
  }
}

/// Only parses the code fragment passed to the voice tool, never an address or a transcript.
/// Format validation still belongs to Eircode.normalize; a match does not prove an assigned address.
enum SpokenEircode {
  private struct Part {
    let value: String
    let count: Int
  }
  private enum Explanation { case absent, end(Int), conflicting }
  private static let letterNames: [String: String] = [
    "ay": "A", "bee": "B", "be": "B", "see": "C", "sea": "C", "cee": "C", "dee": "D",
    "ee": "E", "ef": "F", "eff": "F", "gee": "G", "aitch": "H", "haitch": "H", "eye": "I",
    "jay": "J", "kay": "K", "el": "L", "ell": "L", "em": "M", "en": "N", "enn": "N",
    "pee": "P", "cue": "Q", "queue": "Q", "are": "R", "ar": "R", "arr": "R", "ess": "S",
    "tee": "T", "you": "U", "yoo": "U", "vee": "V", "doubleyou": "W", "doubleu": "W",
    "dubya": "W", "ex": "X", "eks": "X", "why": "Y", "zee": "Z", "zed": "Z"
  ]
  private static let phonetics: [String: String] = [
    "alpha": "A", "alfa": "A", "bravo": "B", "charlie": "C", "delta": "D", "echo": "E",
    "foxtrot": "F", "golf": "G", "hotel": "H", "india": "I", "juliet": "J", "juliett": "J",
    "kilo": "K", "lima": "L", "mike": "M", "november": "N", "oscar": "0", "papa": "P",
    "quebec": "Q", "romeo": "R", "sierra": "S", "tango": "T", "uniform": "U", "victor": "V",
    "whiskey": "W", "whisky": "W", "xray": "X", "yankee": "Y", "zulu": "Z"
  ]

  static func check(_ raw: String) -> CheckedEircode? {
    guard !raw.isEmpty, raw.utf8.count <= 320, raw.count <= 160 else { return nil }
    // Preserve valid literal chunks before interpreting words such as TREE as the spoken number three.
    if let code = Eircode.normalize(raw) { return CheckedEircode(eircode: code) }
    if let code = Eircode.normalize(raw.uppercased().replacingOccurrences(of: "O", with: "0")) {
      return CheckedEircode(eircode: code)
    }
    let separators = CharacterSet.whitespacesAndNewlines.union(
      CharacterSet(charactersIn: "-,.;:/–—"))
    let tokens = raw.lowercased().components(separatedBy: separators).filter { !$0.isEmpty }
    guard tokens.count <= 64 else { return nil }
    guard let compact = characters(tokens), let code = Eircode.normalize(compact) else {
      return nil
    }
    return CheckedEircode(eircode: code)
  }

  static func prefix(_ raw: String) -> String? {
    guard raw.count <= 160, raw.utf8.count <= 320 else { return nil }
    let literal = (check(raw)?.eircode ?? raw).uppercased()
      .filter { !$0.isWhitespace }.replacingOccurrences(of: "O", with: "0")
    if validPrefix(literal) { return literal }
    let tokens = raw.lowercased().components(
      separatedBy:
        CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-,.;:/–—"))
    )
    .filter { !$0.isEmpty }
    guard tokens.count <= 64, let result = characters(tokens), validPrefix(result) else {
      return nil
    }
    return result
  }
  private static func validPrefix(_ value: String) -> Bool {
    guard !value.isEmpty, value.count <= 7 else { return false }
    let letters = "ACDEFHKNPRTVWXY"
    for (index, character) in value.enumerated() {
      let digit = "0123456789".contains(character)
      switch index {
      case 0: if !letters.contains(character) { return false }
      case 1: if !digit { return false }
      case 2: if !digit && !(value.hasPrefix("D6W") && character == "W") { return false }
      default: if !digit && !letters.contains(character) { return false }
      }
    }
    return !value.hasPrefix("D") || value.count < 3
      || IrishAddressPresets.dublinDistricts.contains(String(value.prefix(3)))
  }

  private static func characters(_ tokens: [String]) -> String? {
    var result = ""
    var index = 0
    while index < tokens.count {
      var repetitions = 1
      if tokens[index] == "triple" || (tokens[index] == "double" && !isDoubleYou(tokens, index)) {
        repetitions = tokens[index] == "double" ? 2 : 3
        index += 1
      }
      guard let part = part(tokens, index), repetitions == 1 || part.value.count == 1 else {
        return nil
      }
      result += String(repeating: part.value, count: repetitions)
      index += part.count
      switch explanationEnd(tokens, index, matching: part.value) {
      case .absent: break
      case .end(let next): index = next
      case .conflicting: return nil
      }
      guard result.count <= 7 else { return nil }
    }
    return result
  }

  private static func isDoubleYou(_ tokens: [String], _ index: Int) -> Bool {
    tokens.indices.contains(index + 1) && ["you", "u", "yoo"].contains(tokens[index + 1])
  }
  private static func part(_ tokens: [String], _ index: Int) -> Part? {
    guard tokens.indices.contains(index) else { return nil }
    let token = tokens[index]
    if token == "double", isDoubleYou(tokens, index) { return Part(value: "W", count: 2) }
    if ["x", "ex", "eks"].contains(token), tokens.indices.contains(index + 1),
      tokens[index + 1] == "ray" {
      return Part(value: "X", count: 2)
    }
    if let value = SpokenDigits.values[token] ?? letterNames[token] ?? phonetics[token] {
      return Part(value: value, count: 1)
    }
    if token.range(of: "^o+h+$", options: .regularExpression) != nil {
      return Part(value: "0", count: 1)
    }
    let literal = token.uppercased().replacingOccurrences(of: "O", with: "0")
    guard (1...7).contains(literal.count),
      literal.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) })
    else { return nil }
    return Part(value: literal, count: 1)
  }
  private static func explanationEnd(_ tokens: [String], _ index: Int, matching value: String)
    -> Explanation {
    guard value.count == 1, tokens.indices.contains(index) else { return .absent }
    let start: Int
    if tokens[index] == "for" {
      start = index + 1
    } else if tokens[index] == "as", tokens.indices.contains(index + 1), tokens[index + 1] == "in" {
      start = index + 2
    } else {
      return .absent
    }
    guard tokens.indices.contains(start), phonetics[tokens[start]] != nil || tokens[start] == "x",
      let explained = part(tokens, start)
    else { return .absent }
    guard explained.value == value else { return .conflicting }
    return .end(start + explained.count)
  }
}
