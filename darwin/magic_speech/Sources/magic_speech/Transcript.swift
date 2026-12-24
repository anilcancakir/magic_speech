import Foundation

/// Everything heard in one listen.
///
/// After a pause the recogniser may drop the phrase before it and start over,
/// so a result is either the current phrase, revised, or the start of the next.
/// It works on plain values, so `test/darwin/main.swift` tests it without a phone.
struct Transcript {
  /// Whether this system marks the result that closes a phrase. Where it
  /// does not, a phrase that starts over is told from its text.
  private let marksPhrases: Bool

  private var earlier: [String] = []

  /// The current phrase, or the last one when that is closed.
  private(set) var phrase = ""
  private(set) var isClosed = false

  /// Where the closed phrase ends in the audio, in seconds, if the system said so.
  private var closedUntil: TimeInterval?

  init(marksPhrases: Bool) {
    self.marksPhrases = marksPhrases
  }

  var words: String { (earlier + [phrase]).filter { !$0.isEmpty }.joined(separator: " ") }

  /// Adds the `text` of one result. `time` is its place in the audio, nil when
  /// the system did not say, as in most partial results. Answers whether it
  /// starts a phrase after another one instead of revising it.
  @discardableResult
  mutating func add(
    _ text: String, at time: ClosedRange<TimeInterval>?, closesPhrase: Bool
  ) -> Bool {
    // The final result may be empty when the last phrase was closed before it.
    guard !text.isEmpty else { return false }

    let isNew = startsNewPhrase(text, at: time, closesPhrase: closesPhrase)
    if isNew { earlier.append(phrase) }
    phrase = text
    isClosed = closesPhrase
    closedUntil = closesPhrase ? time?.upperBound : nil

    return isNew
  }

  private func startsNewPhrase(
    _ text: String, at time: ClosedRange<TimeInterval>?, closesPhrase: Bool
  ) -> Bool {
    guard isClosed else { return !marksPhrases && startsOver(text) }
    guard closesPhrase else { return true }

    if let time = time, let closedUntil = closedUntil { return time.lowerBound >= closedUntil }

    return !beginsLikePhrase(letters(text))
  }

  /// Whether `text` is too short, or too different, to be the current phrase
  /// with a few words revised.
  private func startsOver(_ text: String) -> Bool {
    // "twenty five" becomes "25" in the same phrase.
    let isDigit: (Character) -> Bool = { $0.isNumber }
    if text.contains(where: isDigit) && !phrase.contains(where: isDigit) { return false }

    let new = letters(text)
    let old = letters(phrase)

    return new.count * 2 <= old.count || (new.count < old.count && !beginsLikePhrase(new))
  }

  private func beginsLikePhrase(_ new: [Character]) -> Bool {
    let old = letters(phrase)
    let shared = zip(new, old).prefix { $0 == $1 }.count

    return shared * 2 >= min(new.count, old.count)
  }

  private func letters(_ text: String) -> [Character] {
    text.lowercased().filter { $0.isLetter || $0.isNumber }
  }
}
