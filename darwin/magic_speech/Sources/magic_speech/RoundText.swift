import Foundation

/// Turns the results of one round into what a wake reports: one phrase at a
/// time, each closed once, and one final report.
///
/// It works on plain values, so `test/darwin/rounds/main.swift` tests it
/// without a recogniser.
struct RoundText {
  struct Phrase: Equatable {
    let words: String

    /// Whether no later report revises it.
    let closes: Bool

    /// Whether the round is over.
    let isFinal: Bool
  }

  private(set) var isOver = false

  /// Whether the round heard no words at all.
  var isEmpty: Bool { transcript.words.isEmpty }

  private var transcript: Transcript

  init(marksPhrases: Bool) {
    transcript = Transcript(marksPhrases: marksPhrases)
  }

  /// Takes one result, and answers what is new about it. After the final one it
  /// answers nothing.
  mutating func hear(
    _ text: String, at time: ClosedRange<TimeInterval>?, closesPhrase: Bool, isFinal: Bool
  ) -> [Phrase] {
    guard !isOver else { return [] }
    guard !text.isEmpty else { return isFinal ? finish() : [] }

    let before = transcript
    let isNew = transcript.add(text, at: time, closesPhrase: closesPhrase)
    isOver = isFinal

    var phrases: [Phrase] = []
    if isNew && !before.isClosed {
      phrases.append(Phrase(words: before.phrase, closes: true, isFinal: false))
    }

    // A phrase that was reported as closed stays as it was. Only what the
    // revision adds behind it is news.
    let words = before.isClosed && !isNew ? words(of: text, behind: before.phrase) : text
    if !words.isEmpty || isFinal {
      phrases.append(Phrase(words: words, closes: closesPhrase || isFinal, isFinal: isFinal))
    }

    return phrases
  }

  /// Ends a round whose recogniser says no more, with the phrase left open.
  mutating func finish() -> [Phrase] {
    guard !isOver else { return [] }

    isOver = true

    return [
      Phrase(words: transcript.isClosed ? "" : transcript.phrase, closes: true, isFinal: true)
    ]
  }

  private func words(of text: String, behind phrase: String) -> String {
    text.split(separator: " ").dropFirst(phrase.split(separator: " ").count)
      .joined(separator: " ")
  }
}
