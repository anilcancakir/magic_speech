import AVFoundation
import Speech

/// One listen: a microphone and the one request it feeds, on a recogniser that
/// is held to the device. Everything here runs on the main queue.
final class Listen {
  let id: Int

  /// The words so far, and whether they are the final ones.
  var onWords: ((String, Bool) -> Void)?

  /// The microphone closed. A failure is named only when something went wrong.
  var onEnd: ((String?) -> Void)?

  /// How loud it is, 0...1, about ten times a second. Set it before `start`:
  /// without it nothing is measured.
  var onLevel: ((Double) -> Void)?

  private let recognizer: SFSpeechRecognizer
  private let request: SFSpeechAudioBufferRecognitionRequest
  private let microphone: Microphone

  private var task: SFSpeechRecognitionTask?
  private var transcript: Transcript
  private var meter = LevelMeter()

  /// Nil when the system does not recognise `localeId` on the device: this very
  /// recogniser is the one that listens, so no other instance answers for it.
  init?(id: Int, localeId: String, settings: SpeechSettings) {
    guard let recognizer = Listen.recognizer(for: localeId) else { return nil }

    self.id = id
    self.recognizer = recognizer
    request = settings.makeRequest()
    microphone = Microphone(settings: settings)
    if #available(iOS 18.0, macOS 15.0, *) {
      transcript = Transcript(marksPhrases: true)
    } else {
      transcript = Transcript(marksPhrases: false)
    }
  }

  /// The recogniser for `localeId`, only if it works on the device. Creating it
  /// asks for no permission.
  static func recognizer(for localeId: String) -> SFSpeechRecognizer? {
    let locale = Locale(identifier: localeId)

    // For a language it does not know, the system may answer with the keyboard's.
    guard let recognizer = SFSpeechRecognizer(locale: locale),
      recognizer.locale.languageCode == locale.languageCode,
      recognizer.supportsOnDeviceRecognition
    else { return nil }

    return recognizer
  }

  /// Opens the microphone for at most `longest`, whoever is left to close it.
  func start(for longest: DispatchTimeInterval) throws {
    task = recognizer.recognitionTask(with: request) { [weak self] result, error in
      self?.heard(result, error)
    }

    microphone.onLost = { [weak self] in self?.onEnd?(nil) }
    if onLevel != nil {
      microphone.onLevel = { [weak self] decibels, seconds in self?.measured(decibels, seconds) }
    }

    do {
      try microphone.open()
    } catch {
      cancel()
      throw error
    }

    microphone.start(request, with: .unheard)
    DispatchQueue.main.asyncAfter(deadline: .now() + longest) { [weak self] in self?.stop() }
  }

  /// Closes the microphone; the final words or an error still follow.
  func stop() {
    microphone.close()
  }

  func cancel() {
    task?.cancel()
    microphone.close()
  }

  private func measured(_ decibels: Double, _ seconds: TimeInterval) {
    guard let stretch = meter.add(decibels, lasting: seconds) else { return }

    onLevel?(LevelMeter.share(of: stretch.decibels))
  }

  private func heard(_ result: SFSpeechRecognitionResult?, _ error: Error?) {
    if let result = result {
      add(result)
      onWords?(transcript.words, result.isFinal)
    }

    guard let error = error as NSError? else { return }

    let heardNothing = error.domain == "kAFAssistantErrorDomain" && error.code == 1110
    onEnd?(heardNothing ? nil : "interrupted")
  }

  private func add(_ result: SFSpeechRecognitionResult) {
    let closesPhrase = result.isFinal || result.speechRecognitionMetadata != nil

    // Partial results often carry only zeros for the time.
    var time: ClosedRange<TimeInterval>?
    let segments = result.bestTranscription.segments
    if let first = segments.first, let last = segments.last,
      last.timestamp + last.duration > first.timestamp
    {
      time = first.timestamp...(last.timestamp + last.duration)
    }

    transcript.add(
      result.bestTranscription.formattedString, at: time, closesPhrase: closesPhrase)
  }
}
