import Foundation
import Speech

/// What a wake needs of a microphone. A bench stands in for the real one with
/// recordings.
protocol WakeAudio: AnyObject {
  var onLevel: ((Double, TimeInterval) -> Void)? { get set }
  var onLost: (() -> Void)? { get set }

  func open() throws
  func start(_ request: SFSpeechAudioBufferRecognitionRequest, with start: AudioFeed.Start)
  func finishRequest()
  func close()
}

extension Microphone: WakeAudio {}

/// One wake: an open microphone and round after round on it, each with a
/// request of its own, on a recogniser that is held to the device. Everything
/// here runs on the main queue.
///
/// The recogniser takes one request at a time, and a second one ends the first
/// without its final text. So a round that is to say its last words is waited
/// for, and one whose words nobody needs is cancelled first.
final class Wake {
  /// How long the final text may take. It is about 40 ms, but more than a second
  /// was measured for the first request of a process. `AudioFeed` keeps as much
  /// audio, so the next round misses nothing meanwhile.
  private static let finalTextWithin: TimeInterval = 2

  let id: Int

  /// A phrase and the number of its round.
  var onPhrase: ((RoundText.Phrase, Int) -> Void)?

  /// The microphone closed. A failure is named only when something went wrong.
  var onEnd: ((String?) -> Void)?

  /// How loud it is, 0...1, about ten times a second.
  var onLevel: ((Double) -> Void)?

  private let recognizer: SFSpeechRecognizer
  private let settings: SpeechSettings
  private let audio: WakeAudio

  private var clock: RoundClock
  private var meter = LevelMeter()

  private var round = 0
  private var task: SFSpeechRecognitionTask?
  private var text = RoundText(marksPhrases: Transcript.systemMarksPhrases)

  /// Whether the round got all its audio and only the final text is awaited.
  private var isFinishing = false

  /// Whether no round follows this one.
  private var isStopping = false
  private var isClosed = false

  private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

  /// Nil when the system does not recognise `localeId` on the device. `silence`
  /// is the quiet that ends a command.
  init?(
    id: Int, localeId: String, silence: TimeInterval, settings: SpeechSettings, audio: WakeAudio
  ) {
    guard let recognizer = Listen.recognizer(for: localeId) else { return nil }

    self.id = id
    self.recognizer = recognizer
    self.settings = settings
    self.audio = audio
    clock = RoundClock(silence: silence)
  }

  func start() throws {
    audio.onLevel = { [weak self] decibels, seconds in self?.measured(decibels, seconds) }
    audio.onLost = { [weak self] in self?.end(nil) }
    try audio.open()

    begin(with: .unheard)
  }

  /// Whether a command is taken. While it is, only its silence ends the round.
  func takeCommand(_ isOn: Bool) {
    clock.isTakingCommand = isOn
  }

  /// Ends the round, whose final text still follows.
  func finishRound() {
    guard !isClosed, !isFinishing, !text.isOver else { return }

    isFinishing = true
    clock.end()
    audio.finishRequest()

    let finished = round
    DispatchQueue.main.asyncAfter(deadline: .now() + Wake.finalTextWithin) { [weak self] in
      guard let self = self, finished == self.round, !self.text.isOver else { return }

      self.task?.cancel()
      self.finished(with: self.text.finish(), isFailure: true)
    }
  }

  /// Closes the microphone; the final text of the round still follows.
  func stop() {
    isStopping = true
    finishRound()
    audio.close()
  }

  func cancel() {
    isClosed = true
    task?.cancel()
    audio.close()
  }

  // MARK: - Rounds

  private func begin(with start: AudioFeed.Start) {
    round += 1
    isFinishing = false
    text = RoundText(marksPhrases: Transcript.systemMarksPhrases)

    let request = settings.makeRequest()
    task = recognizer.recognitionTask(with: request) { [weak self, round] result, error in
      self?.heard(result, error, in: round)
    }
    audio.start(request, with: start)
    clock.begin(at: now)
  }

  private func replaceRound() {
    clock.end()
    task?.cancel()
    begin(with: .last(RoundClock.replay))
  }

  private func measured(_ decibels: Double, _ seconds: TimeInterval) {
    guard !isClosed else { return }

    switch clock.add(decibels, lasting: seconds, at: now) {
    case .goOn: break
    case .swap: replaceRound()
    case .finish: finishRound()
    }

    if let stretch = meter.add(decibels, lasting: seconds) {
      onLevel?(LevelMeter.share(of: stretch.decibels))
    }
  }

  private func heard(_ result: SFSpeechRecognitionResult?, _ error: Error?, in round: Int) {
    // A cancelled round still reports its own end.
    guard !isClosed, round == self.round, !text.isOver else { return }

    if let result = result {
      let words = result.bestTranscription.formattedString
      clock.hear(words, at: now)

      let phrases = text.hear(
        words, at: result.time, closesPhrase: result.closesPhrase, isFinal: result.isFinal)
      if text.isOver { return finished(with: phrases, isFailure: false) }

      report(phrases, of: round)
    }

    if let error = error {
      finished(with: text.finish(), isFailure: !error.meansNothingHeard)
    }
  }

  /// The round said its last `phrases`. They are reported once the next one has
  /// begun, so that whoever hears them finds a wake that listens.
  private func finished(with phrases: [RoundText.Phrase], isFailure: Bool) {
    let wait = clock.wait(isAsked: isFinishing, isFailure: isFailure, at: now)
    if !isFinishing {
      clock.end()
      audio.finishRequest()
    }

    guard let wait = wait, wait > 0 else {
      return goOn(after: phrases, isBroken: wait == nil)
    }

    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
      self?.goOn(after: phrases, isBroken: false)
    }
  }

  private func goOn(after phrases: [RoundText.Phrase], isBroken: Bool) {
    guard !isClosed else { return }

    let finished = round
    if isStopping || isBroken {
      report(phrases, of: finished)
      end(isBroken ? "interrupted" : nil)
    } else {
      // A round that died without a word leaves its audio to the next one.
      begin(with: !isFinishing && text.isEmpty ? .again : .unheard)
      report(phrases, of: finished)
    }
  }

  private func report(_ phrases: [RoundText.Phrase], of round: Int) {
    for phrase in phrases { onPhrase?(phrase, round) }
  }

  private func end(_ failure: String?) {
    guard !isClosed else { return }

    cancel()
    onEnd?(failure)
  }
}
