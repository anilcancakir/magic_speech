// Tests Transcript.swift without a phone or a simulator. CLAUDE.md has the
// command; ci.yml runs it.

import Foundation

struct Heard {
  let text: String
  var at: ClosedRange<TimeInterval>?
  var closes = false
}

var failures = 0

func expect(
  _ words: String, marksPhrases: Bool, from results: [Heard], _ description: String
) {
  var transcript = Transcript(marksPhrases: marksPhrases)
  for result in results {
    transcript.add(result.text, at: result.at, closesPhrase: result.closes)
  }

  let passed = transcript.words == words
  failures += passed ? 0 : 1
  print("\(passed ? "ok  " : "FAIL") \(description)")
  if !passed { print("     expected \"\(words)\", got \"\(transcript.words)\"") }
}

// MARK: - Phrases that the system marks as closed

expect(
  "hello there", marksPhrases: true,
  from: [Heard(text: "hello"), Heard(text: "hell"), Heard(text: "hello there")],
  "a partial result replaces the one before it")

expect(
  "Hello there. How are you?", marksPhrases: true,
  from: [
    Heard(text: "hello there"),
    Heard(text: "Hello there.", at: 0.2...1.1, closes: true),
    Heard(text: "how"),
    Heard(text: "how are you"),
    Heard(text: "How are you?", at: 3.0...4.0, closes: true),
  ],
  "a partial result after a closed phrase starts a new one")

expect(
  "one two three", marksPhrases: true,
  from: [
    Heard(text: "one", at: 0.1...0.5, closes: true),
    Heard(text: "two", at: 2.0...2.5, closes: true),
    Heard(text: "three", at: 4.0...4.5, closes: true),
  ],
  "closed phrases in a row are all kept")

expect(
  "one one", marksPhrases: true,
  from: [
    Heard(text: "one", at: 0.1...0.5, closes: true),
    Heard(text: "one", at: 2.0...2.5, closes: true),
  ],
  "a repeated word later in the audio is a new phrase")

expect(
  "Hello, there.", marksPhrases: true,
  from: [
    Heard(text: "hello there", at: 0.2...1.1, closes: true),
    Heard(text: "Hello, there.", at: 0.2...1.2, closes: true),
  ],
  "a closed phrase that starts inside the last one revises it")

expect(
  "Hello, there.", marksPhrases: true,
  from: [
    Heard(text: "hello there", closes: true),
    Heard(text: "Hello, there.", closes: true),
  ],
  "without times, a similar closed phrase is a revision")

expect(
  "hello there how are you", marksPhrases: true,
  from: [
    Heard(text: "hello there", closes: true),
    Heard(text: "how are you", closes: true),
  ],
  "without times, a different closed phrase is a new one")

expect(
  "hello there", marksPhrases: true,
  from: [
    Heard(text: "hello there", at: 0.2...1.1, closes: true),
    Heard(text: "", closes: true),
  ],
  "an empty final result takes nothing away")

expect(
  "an ice", marksPhrases: true,
  from: [Heard(text: "a nice cream"), Heard(text: "an ice")],
  "a shorter partial result is a revision where the system marks phrases")

// MARK: - Phrases that nothing marks

expect(
  "hello there my friend how are you", marksPhrases: false,
  from: [
    Heard(text: "hello there my friend"),
    Heard(text: "how"),
    Heard(text: "how are you"),
    Heard(text: "how are you", at: 3.0...4.0, closes: true),
  ],
  "a result that starts over keeps the phrase before it")

expect(
  "I went home I slept", marksPhrases: false,
  from: [Heard(text: "I went home"), Heard(text: "I"), Heard(text: "I slept")],
  "starting over with the same word keeps the phrase before it")

expect(
  "goodbye", marksPhrases: false,
  from: [Heard(text: "good bye"), Heard(text: "goodbye")],
  "words written as one are a revision")

expect(
  "it costs 25", marksPhrases: false,
  from: [Heard(text: "it costs twenty five"), Heard(text: "it costs 25")],
  "a number written in digits is a revision")

expect(
  "2025", marksPhrases: false,
  from: [Heard(text: "twenty twenty five"), Heard(text: "2025")],
  "a number alone, written in digits, is a revision")

expect(
  "Hello there my friend.", marksPhrases: false,
  from: [
    Heard(text: "hello there my friend"),
    Heard(text: "Hello there my friend.", at: 0.1...2.0, closes: true),
  ],
  "the final result of one phrase does not repeat it")

exit(failures == 0 ? 0 : 1)
