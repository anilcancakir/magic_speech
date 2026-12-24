// Tests LevelMeter.swift and SilenceGate.swift without a microphone. ci.yml
// has the command.

import Foundation

var failures = 0

func expect(_ passed: Bool, _ description: String, _ got: Any) {
  failures += passed ? 0 : 1
  print("\(passed ? "ok  " : "FAIL") \(description)")
  if !passed { print("     got \(got)") }
}

/// Levels of 100 ms each, as a voice at arm's length makes them: loud vowels,
/// and the dips of a stop consonant.
let sentence: [Double] = [
  -20, -17, -24, -31, -18, -16, -27, -22, -19, -34, -21, -18, -25, -20, -26,
]

/// A gate that heard every level of `heard`, cut into buffers of `buffer` seconds.
func gate(_ heard: [Double], buffer: TimeInterval = 0.1) -> SilenceGate {
  var gate = SilenceGate()
  let buffers = Int((Double(heard.count) * 0.1 / buffer).rounded())
  for index in 0..<buffers {
    gate.add(heard[Int((Double(index) + 0.5) * buffer / 0.1)], lasting: buffer)
  }
  return gate
}

func quiet(_ level: Double, tenths: Int) -> [Double] {
  // A room is never perfectly even.
  (0..<tenths).map { level + ($0 % 2 == 0 ? 1 : -1) }
}

func quietFor(_ gate: SilenceGate) -> TimeInterval {
  if case .quiet(let seconds) = gate.answer { return seconds }
  return -1
}

// MARK: - Speaking and quiet

expect(
  SilenceGate().answer == .cannotTell, "without a sound there is no answer", SilenceGate().answer)

for (room, level) in [("silent", -100.0), ("quiet", -58), ("noisy", -37)] {
  let before = quiet(level, tenths: 10)

  let speaking = gate(before + sentence)
  expect(speaking.answer == .speaking, "a voice in a \(room) room is speaking", speaking.answer)

  let after = gate(before + sentence + quiet(level, tenths: 7))
  expect(
    abs(quietFor(after) - 0.7) < 0.01, "0.7 s after a voice in a \(room) room are 0.7 s of quiet",
    after.answer)

  let again = gate(before + sentence + quiet(level, tenths: 7) + sentence.prefix(3))
  expect(
    again.answer == .speaking, "a voice that goes on in a \(room) room is speaking", again.answer)
}

expect(
  quietFor(gate(quiet(-58, tenths: 20))) > 1.9, "a quiet room before any voice is quiet",
  gate(quiet(-58, tenths: 20)).answer)

let knocked = gate(quiet(-58, tenths: 10) + [-30] + quiet(-58, tenths: 3))
expect(abs(quietFor(knocked) - 0.3) < 0.01, "a short sound starts the quiet anew", knocked.answer)

// MARK: - The size of the buffers

for buffer in [0.02, 0.1, 0.4] {
  let after = gate(
    quiet(-50, tenths: 12) + sentence + [-24] + quiet(-50, tenths: 12), buffer: buffer)
  expect(
    abs(quietFor(after) - 1.2) <= max(0.1, buffer) + 0.01,
    "buffers of \(Int(buffer * 1000)) ms measure the same quiet", after.answer)
}

// MARK: - A floor that adapts

let long = (0..<8).flatMap { _ in sentence }
var longest = 0.0
var talk = SilenceGate()
for level in quiet(-50, tenths: 10) + long {
  talk.add(level, lasting: 0.1)
  if level > -50 + 5 { longest = max(longest, quietFor(talk)) }
}
expect(longest < 0.35, "twelve seconds without a breath hold no silence", longest)

let fan = gate(sentence + quiet(-58, tenths: 20) + quiet(-38, tenths: 60))
expect(fan.answer != .speaking, "a fan that starts is not a voice for long", fan.answer)

// MARK: - Rooms that are too loud

let loud = gate(quiet(-24, tenths: 30) + [-20, -19, -22, -21])
expect(loud.answer == .cannotTell, "a voice hardly above a loud room gives no answer", loud.answer)

let first = gate(Array(sentence.prefix(2)))
expect(first.answer == .cannotTell, "a voice before any quiet gives no answer", first.answer)

// MARK: - The level an app draws

func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }

expect(
  near(LevelMeter.share(of: -.infinity), 0), "digital silence is 0",
  LevelMeter.share(of: -.infinity))
expect(near(LevelMeter.share(of: 0), 1), "full scale is 1", LevelMeter.share(of: 0))
expect(
  (0.4...0.9).contains(LevelMeter.share(of: -25)), "a voice sits in the upper half",
  LevelMeter.share(of: -25))

var meter = LevelMeter()
let blocks = (0..<100).compactMap { _ in meter.add(-20, lasting: 0.02) }
expect(
  (9...13).contains(blocks.count * 10 / 20), "20 ms buffers make about ten levels a second",
  blocks.count)
expect(blocks.allSatisfy { near($0.decibels, -20) }, "an even sound keeps its level", blocks)

var halves = LevelMeter()
_ = halves.add(-.infinity, lasting: 0.05)
let half = halves.add(-20, lasting: 0.05)
expect(
  near(half?.decibels ?? 0, -23.0103), "a sound for half the time has half the power", half as Any)

exit(failures == 0 ? 0 : 1)
