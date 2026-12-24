import Foundation

/// Tells a voice from the room by loudness alone.
///
/// It compares each moment with the quietest one of the last seconds, so it
/// adapts to the room and to the microphone. It works on plain values, so
/// `test/darwin/levels/main.swift` tests it without a microphone.
struct SilenceGate {
  enum Answer: Equatable {
    case speaking
    case quiet(for: TimeInterval)

    /// The room is loud, and nothing in it stood out lately.
    case cannotTell
  }

  /// No room counts as quieter than this, or a breath in a silent one would be
  /// a voice.
  private static let stillRoom = -60.0

  /// How far a voice stands above the room, in dB.
  private static let margin = 8.0

  /// The room above which a voice may hide in it.
  private static let loudRoom = -45.0

  /// What the loudest moment must have above a loud room, in dB, before the
  /// gate trusts that a voice stands out there.
  private static let contrast = 14.0

  /// Long enough to hold a dip between two words, short enough to accept a fan
  /// that starts as part of the room.
  private static let roomWindow: TimeInterval = 4

  /// How long a voice proves that one can be told from the room.
  private static let voiceWindow: TimeInterval = 10

  private(set) var answer = Answer.cannotTell

  private var meter = LevelMeter()

  /// The last stretches, the newest last, as far back as `voiceWindow`.
  private var heard: [(decibels: Double, seconds: TimeInterval)] = []
  private var quietFor: TimeInterval = 0

  /// Adds one buffer by its RMS in dBFS.
  mutating func add(_ decibels: Double, lasting seconds: TimeInterval) {
    guard let stretch = meter.add(decibels, lasting: seconds) else { return }

    heard.append((max(stretch.decibels, SilenceGate.stillRoom), stretch.seconds))
    forget()

    let room = quietest(within: SilenceGate.roomWindow)
    let loudest = heard.map(\.decibels).max() ?? room
    let isSpeaking = stretch.decibels > room + SilenceGate.margin
    quietFor = isSpeaking ? 0 : quietFor + stretch.seconds

    if room > SilenceGate.loudRoom && loudest < room + SilenceGate.contrast {
      answer = .cannotTell
    } else {
      answer = isSpeaking ? .speaking : .quiet(for: quietFor)
    }
  }

  private mutating func forget() {
    var length = heard.reduce(0) { $0 + $1.seconds }
    while let oldest = heard.first, length - oldest.seconds >= SilenceGate.voiceWindow {
      length -= oldest.seconds
      heard.removeFirst()
    }
  }

  private func quietest(within window: TimeInterval) -> Double {
    var length: TimeInterval = 0
    var quietest = Double.infinity
    for stretch in heard.reversed() where length < window {
      quietest = min(quietest, stretch.decibels)
      length += stretch.seconds
    }

    return quietest
  }
}
