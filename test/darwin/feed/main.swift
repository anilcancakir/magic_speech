// Tests AudioFeed.swift without a microphone: which samples reach which request.
// ci.yml has the command.

import AVFoundation
import Speech

/// A request that keeps what it is given instead of recognising it.
final class HeardRequest: SFSpeechAudioBufferRecognitionRequest {
  private(set) var pieces: [[Float]] = []
  private(set) var isEnded = false

  var samples: [Float] { pieces.flatMap { $0 } }

  override func append(_ audioPCMBuffer: AVAudioPCMBuffer) {
    pieces.append(
      Array(
        UnsafeBufferPointer(
          start: audioPCMBuffer.floatChannelData![0], count: Int(audioPCMBuffer.frameLength))))
  }

  override func endAudio() { isEnded = true }
}

let rate = 1000.0
let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
var failures = 0

func expect(_ passed: Bool, _ description: String, _ got: Any) {
  failures += passed ? 0 : 1
  print("\(passed ? "ok  " : "FAIL") \(description)")
  if !passed { print("     got \(got)") }
}

/// The samples `range`, each with its own number as the value. One buffer is
/// used for all, as the system reuses the buffer of a tap.
let shared = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4000)!
func hear(_ range: Range<Int>, on feed: AudioFeed) {
  shared.frameLength = AVAudioFrameCount(range.count)
  for channel in 0..<2 {
    for (index, value) in range.enumerated() {
      shared.floatChannelData![channel][index] = Float(value)
    }
  }
  feed.take(shared)
}

func numbers(_ range: Range<Int>) -> [Float] { range.map(Float.init) }

// MARK: - One request, as a listen has it

let feed = AudioFeed(format: format)
let first = HeardRequest()
hear(0..<30, on: feed)
feed.start(first, with: .unheard)
hear(30..<100, on: feed)
hear(100..<200, on: feed)
feed.finish()
hear(200..<300, on: feed)
feed.queue.sync {}
expect(
  first.samples == numbers(0..<200), "a request hears everything up to its end", first.samples.count
)
expect(first.isEnded, "a finished request is told that its audio ended", first.isEnded)

// MARK: - The next one goes on where the last one stopped

let second = HeardRequest()
feed.start(second, with: .unheard)
hear(300..<400, on: feed)
feed.queue.sync {}
expect(
  second.samples == numbers(200..<400), "the next request misses nothing and repeats nothing",
  second.samples.count)
expect(
  second.pieces.first?.count == 100, "what it missed comes in one piece", second.pieces.map(\.count)
)

// MARK: - A replacement with a replay

hear(400..<3900, on: feed)
let third = HeardRequest()
feed.start(third, with: .last(1.5))
hear(3900..<4000, on: feed)
feed.queue.sync {}
expect(
  second.samples == numbers(200..<3900), "the replaced request hears nothing more",
  second.samples.count)
expect(
  third.samples == numbers(2400..<4000), "the replacement hears the last 1.5 s again",
  third.samples.count)
expect(
  third.pieces.first?.count == 1500, "the replay comes in one piece", third.pieces.map(\.count))

// MARK: - A request that died

let dead = HeardRequest()
feed.start(dead, with: .last(0.5))
hear(4000..<4100, on: feed)
feed.finish()
hear(4100..<4200, on: feed)
let heir = HeardRequest()
feed.start(heir, with: .again)
feed.queue.sync {}
expect(
  heir.samples == numbers(3500..<4200),
  "the next request hears what the dead one got, and the rest",
  heir.samples.count)

// MARK: - The two seconds

feed.finish()
for start in stride(from: 4200, to: 7000, by: 100) { hear(start..<start + 100, on: feed) }
let fourth = HeardRequest()
feed.start(fourth, with: .unheard)
feed.queue.sync {}
expect(
  fourth.samples == numbers(5000..<7000), "a gap longer than the ring gives its last two seconds",
  fourth.samples.count)

// MARK: - Levels

let heardLevels = AudioFeed(format: format)
var levels: [(Double, TimeInterval)] = []
heardLevels.onLevel = { levels.append(($0, $1)) }
shared.frameLength = 100
for channel in 0..<2 {
  for index in 0..<100 { shared.floatChannelData![channel][index] = index % 2 == 0 ? 0.1 : -0.1 }
}
heardLevels.take(shared)
heardLevels.queue.sync {}
expect(
  levels.count == 1 && abs(levels[0].0 + 20) < 0.01 && abs(levels[0].1 - 0.1) < 0.0001,
  "a buffer reports its level in dBFS and its length", levels)

exit(failures == 0 ? 0 : 1)
