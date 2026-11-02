import Foundation

enum SpokenDigits {
  static let values: [String: String] = [
    "zero": "0", "nought": "0", "naught": "0", "oh": "0", "o": "0",
    "one": "1", "won": "1", "two": "2", "to": "2", "too": "2", "three": "3", "tree": "3",
    "four": "4", "for": "4", "fore": "4", "five": "5", "fife": "5", "six": "6", "seven": "7",
    "eight": "8", "ate": "8", "nine": "9", "niner": "9"
  ]
  static func parse(_ raw: String) -> String? {
    guard raw.count <= 500, raw.utf8.count <= 2000 else { return nil }
    let tokens = raw.lowercased().components(
      separatedBy:
        CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-,.()"))
    )
    .filter { !$0.isEmpty }
    var result = ""
    var repeatCount = 1
    for token in tokens {
      if token == "double" || token == "triple" {
        guard repeatCount == 1 else { return nil }
        repeatCount = token == "double" ? 2 : 3
        continue
      }
      if token == "plus" || token == "+" {
        guard result.isEmpty, repeatCount == 1 else { return nil }
        result = "+"
        continue
      }
      let literal = token.hasPrefix("+") && result.isEmpty ? String(token.dropFirst()) : token
      let digits =
        values[literal]
        ?? (literal.range(of: "^o+h+$", options: .regularExpression) != nil ? "0" : literal)
      guard !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }),
        repeatCount == 1 || digits.count == 1
      else { return nil }
      if token.hasPrefix("+") { result = "+" }
      result += String(repeating: digits, count: repeatCount)
      repeatCount = 1
      guard result.filter(\.isNumber).count <= 15 else { return nil }
    }
    return repeatCount == 1 ? result : nil
  }
}
