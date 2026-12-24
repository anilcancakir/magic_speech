import Foundation

/// Decides when a round of a wake ends, and when the next one may begin.
///
/// It takes the levels of the microphone, the texts of the recogniser and the
/// time, all as plain values, so `test/darwin/rounds/main.swift` tests it
/// without a microphone. Times are seconds of any clock that only goes on.
struct RoundClock {
  enum Step {
    case goOn

    /// The round is old and nobody waits for its text: replace it.
    case swap

    /// The command or the talk is over: ask for the final text.
    case finish
  }

  /// The quiet after a text that ends a round without a command. The recogniser
  /// often misses a phrase in a round that heard other speech before it, so the
  /// next call should find a new one.
  static let pause: TimeInterval = 0.5

  /// How much audio the replacement of an old round hears again. A call
  /// survives a cut anywhere in it, which was measured.
  static let replay: TimeInterval = 1.5

  /// How long after a voice its words may come. After the end of a voice the
  /// last word took 0.5 s in the middle and 0.9 s at most on an idle Mac.
  private static let wordsWithin: TimeInterval = 1

  /// The age from which a quiet moment replaces a round.
  private static let old: TimeInterval = 25

  /// The age from which nothing but a command holds the replacement back.
  private static let oldest: TimeInterval = 35

  /// The time between two rounds once the recogniser ended two in a row that
  /// were younger, so that a broken one is not asked in a tight loop. A single
  /// one costs no time: after a swap the old request may end the new one.
  private static let shortest: TimeInterval = 1

  /// The failures in a row that end the wake.
  private static let failuresAllowed = 3

  /// The age at which a round proves that the recogniser works.
  private static let proven: TimeInterval = 10

  /// Whether a command is taken, so that a silence ends the round and nothing
  /// else does.
  var isTakingCommand = false

  private let silence: TimeInterval
  private var gate = SilenceGate()

  private var isRunning = false
  private var began: TimeInterval = 0
  private var failures = 0

  /// Whether the recogniser ended the last round by itself, and at once.
  private var diedYoung = false

  /// When the gate last heard a voice since the last round ended.
  private var voiceAt: TimeInterval?

  /// The last text of this round, and since when it has not changed.
  private var text: (words: String, since: TimeInterval)?

  /// `silence` is the quiet that ends a command.
  init(silence: TimeInterval) {
    self.silence = silence
  }

  mutating func begin(at now: TimeInterval) {
    isRunning = true
    began = now
  }

  /// The round gets no more audio. A voice from here on belongs to the next.
  mutating func end() {
    isRunning = false
    voiceAt = nil
    text = nil
  }

  mutating func hear(_ words: String, at now: TimeInterval) {
    guard !words.isEmpty else { return }

    failures = 0
    if isRunning && words != text?.words { text = (words, now) }
  }

  /// Adds one buffer by its RMS in dBFS, and answers what is due now.
  mutating func add(_ decibels: Double, lasting seconds: TimeInterval, at now: TimeInterval) -> Step
  {
    gate.add(decibels, lasting: seconds)
    if gate.answer == .speaking { voiceAt = now }
    guard isRunning else { return .goOn }

    if isTakingCommand { return isCommandOver(at: now) ? .finish : .goOn }

    if isTalkOver(at: now) { return .finish }

    return isReplacementDue(at: now) ? .swap : .goOn
  }

  /// How long the next round waits after this one is over, nil when there
  /// should be none because the recogniser is broken. `isAsked` says that the
  /// round was finished, not ended by the recogniser.
  mutating func wait(isAsked: Bool, isFailure: Bool, at now: TimeInterval) -> TimeInterval? {
    let age = now - began
    if age >= RoundClock.proven { failures = 0 }
    if isFailure { failures += 1 }
    guard failures < RoundClock.failuresAllowed else { return nil }

    let isSecond = diedYoung
    diedYoung = (!isAsked || isFailure) && age < RoundClock.shortest

    return diedYoung && isSecond ? RoundClock.shortest - age : 0
  }

  /// Whether the gate heard the voice that the text of this round came from.
  /// One that is too soft for it leaves the room quiet while the words come.
  private var isVoiceHeard: Bool {
    guard let voiceAt = voiceAt else { return false }
    guard let text = text else { return true }

    return text.since - voiceAt < RoundClock.wordsWithin
  }

  /// Where only the text tells, it takes twice the silence: the recogniser may
  /// rest for a second while somebody talks.
  private func isCommandOver(at now: TimeInterval) -> Bool {
    let isSettled = text.map { now - $0.since >= 2 * silence } ?? false

    switch gate.answer {
    case .speaking: return false
    case .quiet(let seconds): return seconds >= silence && (isVoiceHeard || isSettled)
    case .cannotTell: return isSettled
    }
  }

  /// Whether a pause follows what this round heard. Its text may still lag
  /// behind the voice, and the final one brings the rest: a phrase in it wakes
  /// as well as one in a partial text.
  private func isTalkOver(at now: TimeInterval) -> Bool {
    guard let text = text else { return false }

    let isSettled = now - text.since >= 2 * RoundClock.pause

    switch gate.answer {
    case .speaking: return false
    case .quiet(let seconds): return seconds >= RoundClock.pause && (isVoiceHeard || isSettled)
    case .cannotTell: return isSettled
    }
  }

  private func isReplacementDue(at now: TimeInterval) -> Bool {
    let age = now - began
    if age >= RoundClock.oldest { return true }

    guard age >= RoundClock.old else { return false }

    switch gate.answer {
    case .speaking: return false
    // As long as the replay, which then holds nothing to hear twice.
    case .quiet(let seconds): return seconds >= RoundClock.replay
    // Better now than by force, which may fall into a call.
    case .cannotTell: return text == nil
    }
  }
}
