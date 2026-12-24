import Foundation

/// Joins the levels of short buffers into even stretches of about 0.1 s.
///
/// The system chooses the size of its buffers. A single one of 20 ms swings too
/// much to be drawn or compared, and one of 100 ms and more is a stretch alone.
struct LevelMeter {
  /// Four buffers of 1024 samples at 48 kHz.
  private static let stretch: TimeInterval = 0.08

  private var energy = 0.0
  private var seconds: TimeInterval = 0

  /// Adds one buffer by its RMS in dBFS, and answers the stretch it completes.
  mutating func add(
    _ decibels: Double, lasting duration: TimeInterval
  ) -> (decibels: Double, seconds: TimeInterval)? {
    energy += pow(10, decibels / 10) * duration
    seconds += duration
    guard seconds >= LevelMeter.stretch else { return nil }

    defer { self = LevelMeter() }

    return (10 * log10(energy / seconds), seconds)
  }

  /// `decibels` as the 0...1 an app draws: a still room is about 0, and a voice
  /// at arm's length fills the upper half.
  static func share(of decibels: Double) -> Double {
    min(max((decibels + 60) / 50, 0), 1)
  }
}
