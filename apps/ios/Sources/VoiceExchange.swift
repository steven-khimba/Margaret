import Foundation

/// A short, ephemeral cross-check for two UI actions. Neither speaker alone can trigger one.
struct VoiceExchange {
  enum Speaker { case caller, assistant }
  enum Action: Equatable { case endCall, keepLayout(String) }
  private struct Turn {
    let speaker: Speaker
    let start: Int
    let key: String?
    var end: Int
    var text: String
    var invalid = false
    var words: String {
      text.lowercased().replacingOccurrences(of: "’", with: "'")
        .replacingOccurrences(of: "'", with: "")
        .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
  }
  private var turns: [Turn] = []
  private var recentIDs: [String] = []
  mutating func append(_ fragment: VoiceInputFragment, from speaker: Speaker, reviewKey: String?) {
    guard !recentIDs.contains(fragment.id) else { return }
    recentIDs.append(fragment.id)
    if recentIDs.count > 128 { recentIDs.removeFirst() }
    if let last = turns.last, fragment.startMs < last.start {
      // Never assemble an actionable exchange from out-of-order turns.
      turns.removeAll()
      return
    }
    if turns.last?.speaker != speaker {
      turns.append(Turn(speaker: speaker, start: fragment.startMs, key: reviewKey, end: fragment.endMs, text: ""))
      if turns.count > 3 { turns.removeFirst() }
    }
    let index = turns.count - 1
    if turns[index].text.utf8.count + fragment.text.utf8.count > 1000 || turns[index].key != reviewKey {
      turns[index].invalid = true
    }
    if !turns[index].invalid { turns[index].text += fragment.text }
    turns[index].end = max(turns[index].end, fragment.endMs)
  }
  var action: Action? {
    guard turns.count >= 2 else { return nil }
    let pair = turns.suffix(2)
    guard let first = pair.first, let last = pair.last else { return nil }
    if first.speaker == .caller, valid(first, last), farewell(first.words, caller: true),
      farewell(last.words, caller: false) { return .endCall }
    // A spoken acknowledgement often starts before the app's debounce expires.
    let questionIndex = last.speaker == .caller ? turns.count - 2 : turns.count - 3
    guard questionIndex >= 0 else { return nil }
    let question = turns[questionIndex], answer = turns[questionIndex + 1]
    guard question.speaker == .assistant, valid(question, answer), let key = question.key,
      key == answer.key, key == last.key, asksToKeep(question), accepts(answer.words) else { return nil }
    return .keepLayout(key)
  }
  private func valid(_ first: Turn, _ second: Turn) -> Bool {
    !first.invalid && !second.invalid && second.start >= first.start && second.start - first.end <= 10000
      && first.end - first.start < 30000 && second.end - second.start < 15000
  }
  private func asksToKeep(_ turn: Turn) -> Bool {
    let clauses = turn.text.lowercased().components(separatedBy: CharacterSet(charactersIn: ".!?"))
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    guard let question = clauses.last else { return false }
    let normalized = question.replacingOccurrences(of: ",", with: "")
    return ["does this look right and should i keep this layout for next time",
      "does this look right and should i keep this layout for future documents",
      "should i keep this layout for next time"].contains(normalized)
  }
  private func accepts(_ words: String) -> Bool {
    let opening = "^(?:(?:alright|all right|okay|ok) )?(?:yes|yeah|yep)"
    let ending = "(?: (?:thats fine|thats right|please|keep it|that looks right))?$"
    return words.range(of: opening + ending, options: .regularExpression) != nil
  }
  private func farewell(_ words: String, caller: Bool) -> Bool {
    let close = caller ? "(?:bye bye|bye|goodbye|you can end the call|please end the call|hang up now)"
      : "(?:bye bye|bye|goodbye|talk soon|take care|talk to you soon)"
    let prefix = caller ? "(?:(?:thats all|thanks a lot|thanks|thank you|okay|great) )*" : "(?:(?:okay|grand|sure) )*"
    let suffix = caller ? "" : "(?: (?:bye|talk soon|take care|bye now|now))?"
    return words.range(of: "^" + prefix + close + suffix + "$", options: .regularExpression) != nil
  }
}
