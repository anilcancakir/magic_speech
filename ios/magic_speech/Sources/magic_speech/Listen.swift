import AVFoundation
import Speech

/// One open microphone, on a recogniser that is held to the device.
///
/// Everything here runs on the main queue, except the tap that hands the audio
/// to the request.
final class Listen {
  let id: Int

  /// The words so far, and whether they are the final ones.
  var onWords: ((String, Bool) -> Void)?

  /// The microphone closed. A failure is named only when something went wrong.
  var onEnd: ((String?) -> Void)?

  private let recognizer: SFSpeechRecognizer
  private let request = SFSpeechAudioBufferRecognitionRequest()
  private let engine = AVAudioEngine()
  private let session = AVAudioSession.sharedInstance()
  private let sessionBefore:
    (category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions)

  private var task: SFSpeechRecognitionTask?
  private var transcript: Transcript
  private var observers: [NSObjectProtocol] = []
  private var isMicrophoneOpen = false

  /// The microphone the request hears, once the tap is on it.
  private var input: AVAudioInputNode?

  /// Nil when the phone does not recognise `localeId` on the device: this very
  /// recogniser is the one that listens, so no other instance answers for it.
  init?(id: Int, localeId: String) {
    guard let recognizer = Listen.recognizer(for: localeId) else { return nil }

    self.id = id
    self.recognizer = recognizer
    sessionBefore = (session.category, session.mode, session.categoryOptions)
    if #available(iOS 18.0, *) {
      transcript = Transcript(marksPhrases: true)
    } else {
      transcript = Transcript(marksPhrases: false)
    }
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    request.taskHint = .dictation
  }

  deinit { closeMicrophone() }

  /// The recogniser for `localeId`, only if it works on the device. Creating it
  /// asks for no permission.
  static func recognizer(for localeId: String) -> SFSpeechRecognizer? {
    let locale = Locale(identifier: localeId)

    // For a language it does not know, iOS may answer with the keyboard's.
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

    isMicrophoneOpen = true
    do {
      try openMicrophone()
    } catch {
      cancel()
      throw error
    }

    observe()
    DispatchQueue.main.asyncAfter(deadline: .now() + longest) { [weak self] in self?.stop() }
  }

  /// Closes the microphone; the final words or an error still follow.
  func stop() {
    closeMicrophone()
  }

  func cancel() {
    task?.cancel()
    closeMicrophone()
  }

  private func openMicrophone() throws {
    try session.setCategory(.record, mode: .measurement, options: [])
    try session.setActive(true, options: .notifyOthersOnDeactivation)
    guard session.isInputAvailable else { throw MicrophoneError.noInput }

    // A format without a rate or a channel makes installTap end the app.
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw MicrophoneError.noInput }

    input.installTap(onBus: 0, bufferSize: 1024, format: format) { [request] buffer, _ in
      request.append(buffer)
    }
    self.input = input
    engine.prepare()
    try engine.start()
  }

  /// Gives the microphone back and puts the audio session's category back.
  private func closeMicrophone() {
    guard isMicrophoneOpen else { return }

    isMicrophoneOpen = false
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
    engine.stop()
    input?.removeTap(onBus: 0)
    request.endAudio()

    // This stops a sound the app itself plays. Before iOS 26 it throws then,
    // but the session is deactivated all the same, so there is nothing to do.
    try? session.setActive(false, options: .notifyOthersOnDeactivation)

    // The listen is over either way, and it was the app's own category.
    try? session.setCategory(
      sessionBefore.category, mode: sessionBefore.mode, options: sessionBefore.options)

    // The notification below holds the engine while it is posted, on a queue
    // that the engine waits for when it is deallocated. Outliving the post
    // keeps the last reference, and so the deallocation, on the main queue.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [engine] in _ = engine }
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
    var closesPhrase = result.isFinal
    if #available(iOS 14.5, *), result.speechRecognitionMetadata != nil { closesPhrase = true }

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

  // MARK: - What takes the microphone away

  private func observe() {
    observe(AVAudioSession.interruptionNotification, from: session) { notification in
      notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        == AVAudioSession.InterruptionType.began.rawValue
    }

    // Opening the microphone changes the route as well, for another reason.
    observe(AVAudioSession.routeChangeNotification, from: session) { notification in
      let reason = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
        .flatMap(AVAudioSession.RouteChangeReason.init)

      return reason == .newDeviceAvailable || reason == .oldDeviceUnavailable
    }

    // The engine stops itself when the hardware changes under it.
    observe(.AVAudioEngineConfigurationChange, from: engine) { [weak self] _ in
      self?.engine.isRunning == false
    }
  }

  private func observe(
    _ name: Notification.Name, from object: Any, endsWhen isLost: @escaping (Notification) -> Bool
  ) {
    observers.append(
      // No queue: with one, the poster waits for the block, and the engine's
      // own queue would wait for the main one while that closes the engine.
      // Nor may the block take a strong self, which would let this listen, and
      // its engine, go on the poster's queue.
      NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) {
        [weak self] notification in
        DispatchQueue.main.async {
          if isLost(notification) { self?.onEnd?(nil) }
        }
      })
  }
}

private enum MicrophoneError: Error {
  case noInput
}
