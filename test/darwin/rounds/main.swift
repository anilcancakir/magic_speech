// Tests RoundClock.swift and RoundText.swift without a microphone: when a round
// of a wake ends, and what it reports. ci.yml has the command.

import Foundation

var failures = 0

func expect(_ passed: Bool, _ description: String, _ got: Any) {
  failures += passed ? 0 : 1
  print("\(passed ? "ok  " : "FAIL") \(description)")
  if !passed { print("     got \(got)") }
}

// MARK: - When a round ends

/// Plays levels of 100 ms each into a clock, and moves the time with them.
struct Room {
  var clock = RoundClock(silence: 0.7)
  var now: TimeInterval = 100

  init() { clock.begin(at: now) }

  /// Answers the first step that is not `goOn` and how long it took.
  @discardableResult
  mutating func hear(_ level: Double, for seconds: TimeInterval) -> (RoundClock.Step, TimeInterval)
  {
    let start = now
    for index in 0..<Int((seconds * 10).rounded()) {
      now += 0.1
      let step = clock.add(level + (index % 2 == 0 ? 1 : -1), lasting: 0.1, at: now)
      if step != .goOn { return (step, now - start) }
    }
    return (.goOn, seconds)
  }

  mutating func hear(text: String) { clock.hear(text, at: now) }
}

let voice = -20.0
let still = -58.0
let machine = -24.0

func near(_ step: (RoundClock.Step, TimeInterval), _ wanted: RoundClock.Step, after: TimeInterval)
  -> Bool
{
  step.0 == wanted && abs(step.1 - after) < 0.15
}

var room = Room()
room.hear(still, for: 1)
room.hear(voice, for: 1)
var step = room.hear(still, for: 10)
expect(step.0 == .goOn, "without a command no silence ends the round", step)

room = Room()
room.hear(still, for: 1)
room.hear(voice, for: 1)
room.clock.isTakingCommand = true
step = room.hear(still, for: 3)
expect(near(step, .finish, after: 0.7), "0.7 s of quiet after a voice end a command", step)

room.clock.end()
room.clock.begin(at: room.now)
step = room.hear(still, for: 10)
expect(step.0 == .goOn, "a round in which nobody spoke waits for the command", step)
room.hear(voice, for: 0.5)
step = room.hear(still, for: 3)
expect(near(step, .finish, after: 0.7), "the command of the next round ends it", step)

room.clock.end()
room.hear(voice, for: 0.3)
room.clock.begin(at: room.now)
step = room.hear(still, for: 3)
expect(near(step, .finish, after: 0.7), "a voice between two rounds counts for the next", step)

room.clock.end()
step = room.hear(voice, for: 0.3)
step = room.hear(still, for: 3)
expect(step.0 == .goOn, "between two rounds there is nothing to end", step)

room = Room()
room.clock.isTakingCommand = true
room.hear(still, for: 3)
room.hear(text: "hey")
step = room.hear(still, for: 3)
expect(near(step, .finish, after: 1.4), "a text from a voice too soft for the gate counts", step)

room = Room()
room.hear(still, for: 1)
room.hear(voice, for: 0.3)
room.hear(still, for: 2)
room.hear(text: "hey pencil")
room.clock.isTakingCommand = true
for words in ["turn", "turn on", "turn on the", "turn on the lights"] {
  room.hear(text: "hey pencil " + words)
  // The recogniser took up to 1.2 s from one text to the next.
  step = room.hear(still, for: 1.2)
  if step.0 != .goOn { break }
}
expect(step.0 == .goOn, "a soft command is not cut, whatever banged before it", step)
step = room.hear(still, for: 3)
expect(near(step, .finish, after: 0.2), "and ends 1.4 s after its last word", step)

room = Room()
room.clock = RoundClock(silence: 0)
room.clock.begin(at: room.now)
room.clock.isTakingCommand = true
step = room.hear(still, for: 3)
expect(step.0 == .goOn, "without any silence a round still waits for a word", step)

// MARK: - A room too loud to tell

room = Room()
room.clock.isTakingCommand = true
step = room.hear(machine, for: 5)
expect(step.0 == .goOn, "a loud room without a text ends nothing", step)
room.hear(text: "hey pencil")
room.hear(machine, for: 1)
room.hear(text: "hey pencil lights")
room.hear(machine, for: 1)
room.hear(text: "hey pencil lights")
step = room.hear(machine, for: 3)
expect(
  near(step, .finish, after: 0.4), "1.4 s without a new text end a command in a loud room", step)

// MARK: - A pause without a command

let pause = RoundClock.pause

room = Room()
room.hear(still, for: 1)
room.hear(voice, for: 2)
room.hear(text: "come here")
step = room.hear(still, for: 5)
expect(near(step, .finish, after: pause), "a pause ends a round that heard a text", step)

room.clock.end()
room.clock.begin(at: room.now)
step = room.hear(still, for: 20)
expect(step.0 == .goOn, "the next round heard nothing, and stays", step)

room = Room()
room.hear(still, for: 1)
room.hear(voice, for: 1)
step = room.hear(still, for: 4)
expect(step.0 == .goOn, "a sound without a text ends nothing", step)

room = Room()
room.hear(still, for: 1)
room.hear(voice, for: 1)
room.hear(still, for: 0.8)
room.hear(text: "hey")
step = room.hear(still, for: 5)
expect(near(step, .finish, after: 0.1), "a text that comes after the pause ends it", step)

room = Room()
room.hear(still, for: 3)
room.hear(text: "hey")
step = room.hear(still, for: 0.6)
expect(step.0 == .goOn, "a voice too soft for the gate is not cut after its first word", step)
room.hear(text: "hey pencil")
step = room.hear(still, for: 5)
expect(
  near(step, .finish, after: 2 * pause), "its text tells the pause, as in a loud room", step)

room = Room()
room.hear(still, for: 1)
room.hear(voice, for: 1)
room.hear(text: "come here")
for _ in 0..<4 {
  room.hear(still, for: 0.3)
  step = room.hear(voice, for: 0.7)
}
expect(step.0 == .goOn && room.now > 105.9, "a breath between two words ends nothing", step)

room = Room()
room.hear(machine, for: 2)
room.hear(text: "come here")
step = room.hear(machine, for: 5)
expect(near(step, .finish, after: 2 * pause), "in a loud room the text tells the pause", step)

// MARK: - The idle swap

room = Room()
step = room.hear(still, for: 60)
expect(near(step, .swap, after: 25), "a quiet round is replaced after 25 s", step)

room = Room()
step = room.hear(machine, for: 60)
expect(near(step, .swap, after: 25), "and so is one without a text in a loud room", step)

room = Room()
room.hear(still, for: 1)
for _ in 0..<33 {
  room.hear(voice, for: 0.7)
  room.hear(still, for: 0.3)
}
step = room.hear(voice, for: 0.5)
expect(step.0 == .goOn, "talk holds the replacement back", step)
step = room.hear(voice, for: 3)
expect(near(step, .swap, after: 0.5), "but for no longer than 35 s", step)

room = Room()
room.hear(still, for: 24)
room.hear(voice, for: 2)
step = room.hear(still, for: 3)
expect(
  near(step, .swap, after: 1.5), "a moment is quiet once the replay would hold no voice", step)

room = Room()
room.clock.isTakingCommand = true
step = room.hear(still, for: 50)
expect(step.0 == .goOn, "a command is never replaced", step)
room.clock.isTakingCommand = false
step = room.hear(still, for: 1)
expect(near(step, .swap, after: 0.1), "an old round is replaced once the command is over", step)
room.clock.end()
room.clock.begin(at: room.now)
step = room.hear(still, for: 60)
expect(near(step, .swap, after: 25), "the replacement is as young as any round", step)

// MARK: - What follows a round that the recogniser ended

var clock = RoundClock(silence: 0.7)
clock.begin(at: 0)
expect(
  clock.wait(isAsked: true, isFailure: false, at: 0.2) == 0,
  "a round that was ended goes on at once",
  clock)
expect(
  clock.wait(isAsked: false, isFailure: false, at: 12) == 0, "an old round goes on at once", clock)
let quick = (0..<3).map { _ in clock.wait(isAsked: false, isFailure: false, at: 0.2) }
expect(
  quick == [0, 0.8, 0.8], "one round that ends at once is replaced at once, more a second apart",
  quick)
_ = clock.wait(isAsked: true, isFailure: false, at: 0.2)
expect(
  clock.wait(isAsked: false, isFailure: false, at: 0.2) == 0, "a round that was ended starts anew",
  clock)

for _ in 0..<50 { _ = clock.wait(isAsked: false, isFailure: false, at: 0) }
expect(
  clock.wait(isAsked: false, isFailure: false, at: 0) == 1, "hearing nothing never ends a wake",
  clock)

clock = RoundClock(silence: 0.7)
clock.begin(at: 0)
let refusals = (0..<3).map { _ in clock.wait(isAsked: false, isFailure: true, at: 0) }
expect(refusals == [0, 1, nil], "the third failure in a row ends the wake", refusals)

clock = RoundClock(silence: 0.7)
clock.begin(at: 0)
let recovered = (0..<9).map { _ -> TimeInterval? in
  clock.hear("hey", at: 0)
  return clock.wait(isAsked: true, isFailure: true, at: 0)
}
expect(
  recovered.dropFirst().allSatisfy { $0 == 1 }, "a text proves the recogniser works", recovered)

let rare = (0..<9).map { _ in clock.wait(isAsked: false, isFailure: true, at: 20) }
expect(rare.allSatisfy { $0 == 0 }, "so does a round that lasted", rare)

// MARK: - What a round reports

typealias Phrase = RoundText.Phrase

func open(_ words: String) -> Phrase { Phrase(words: words, closes: false, isFinal: false) }
func closed(_ words: String) -> Phrase { Phrase(words: words, closes: true, isFinal: false) }
func final(_ words: String) -> Phrase { Phrase(words: words, closes: true, isFinal: true) }

func expect(_ got: [Phrase], _ wanted: [Phrase], _ description: String) {
  expect(got == wanted, description, got)
}

var text = RoundText(marksPhrases: true)
expect(text.isEmpty, true, "a round starts without words")
expect(text.hear("hey pen"), [open("hey pen")], "a partial text stays open")
expect(text.hear("hey pencil", closes: true), [closed("hey pencil")], "a marked text closes")
expect(text.hear("turn"), [open("turn")], "the next phrase does not repeat the closed one")
expect(
  text.hear("turn it off", closes: true, isFinal: true), [final("turn it off")],
  "the final text is the last phrase alone")
expect(text.isOver, true, "a final text ends the round")
expect(text.isEmpty, false, "words that were reported count")
expect(text.hear("turn it off", closes: true, isFinal: true), [], "a round is final once")
expect(text.finish(), [], "and stays so when the recogniser ends as well")

text = RoundText(marksPhrases: true)
expect(text.finish(), [final("")], "a round without a word has an empty final text")
expect(text.isEmpty, true, "and stays without words")

text = RoundText(marksPhrases: true)
_ = text.hear("hey pencil")
expect(text.finish(), [final("hey pencil")], "an open phrase is the final text")

text = RoundText(marksPhrases: true)
_ = text.hear("hey pencil")
expect(
  text.hear("", closes: true, isFinal: true), [final("hey pencil")],
  "an empty final text takes nothing away")

text = RoundText(marksPhrases: true)
_ = text.hear("hey pencil", at: 0.2...1.1, closes: true)
expect(text.finish(), [final("")], "a closed phrase is not said again")

text = RoundText(marksPhrases: true)
_ = text.hear("hey pencil", at: 0.2...1.1, closes: true)
expect(
  text.hear("Hey, Pencil", at: 0.2...1.1, closes: true, isFinal: true), [final("")],
  "nor when the final text revises it")

text = RoundText(marksPhrases: true)
_ = text.hear("hey pencil", at: 0.2...1.1, closes: true)
expect(
  text.hear("Hey pencil lights off", at: 0.2...2.1, closes: true, isFinal: true),
  [final("lights off")], "a final text that goes on after it brings only what is new")

text = RoundText(marksPhrases: false)
_ = text.hear("hey pencil please")
expect(
  text.hear("turn"), [closed("hey pencil please"), open("turn")],
  "where nothing marks a phrase, starting over closes it")

extension RoundText {
  mutating func hear(
    _ text: String, at time: ClosedRange<TimeInterval>? = nil, closes: Bool = false,
    isFinal: Bool = false
  ) -> [Phrase] {
    hear(text, at: time, closesPhrase: closes, isFinal: isFinal)
  }
}

func expect(_ got: Bool, _ wanted: Bool, _ description: String) {
  expect(got == wanted, description, got)
}

exit(failures == 0 ? 0 : 1)
