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
  private var transcript = Transcript()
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

  func start() throws {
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
    try session.setCategory(.record, mode: .measurement, options: .duckOthers)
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

  /// Gives the microphone back and leaves the audio session as it was.
  private func closeMicrophone() {
    guard isMicrophoneOpen else { return }

    isMicrophoneOpen = false
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
    engine.stop()
    input?.removeTap(onBus: 0)
    request.endAudio()

    // Both fail while the app plays a sound of its own. The session is in use
    // then, and is the app's to change.
    try? session.setActive(false, options: .notifyOthersOnDeactivation)
    try? session.setCategory(
      sessionBefore.category, mode: sessionBefore.mode, options: sessionBefore.options)
  }

  private func heard(_ result: SFSpeechRecognitionResult?, _ error: Error?) {
    if let result = result {
      transcript.add(result)
      onWords?(transcript.words, result.isFinal)
    }

    guard let error = error as NSError? else { return }

    let heardNothing = error.domain == "kAFAssistantErrorDomain" && error.code == 1110
    onEnd?(heardNothing ? nil : "unavailable")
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
      NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) {
        [weak self] notification in
        if isLost(notification) { self?.onEnd?(nil) }
      })
  }
}

private enum MicrophoneError: Error {
  case noInput
}

/// Everything heard in one listen.
///
/// On newer iOS versions a pause makes the recogniser drop the phrase before it
/// and start over. The result that closes a phrase carries metadata, so the
/// result after it belongs to a new one.
private struct Transcript {
  private var earlier: [String] = []
  private var phrase = ""
  private var isPhraseClosed = false

  var words: String { (earlier + [phrase]).filter { !$0.isEmpty }.joined(separator: " ") }

  mutating func add(_ result: SFSpeechRecognitionResult) {
    var closesPhrase = false
    if #available(iOS 14.5, *) { closesPhrase = result.speechRecognitionMetadata != nil }

    // The final result may be empty when the last phrase was closed before it.
    let text = result.bestTranscription.formattedString
    guard !text.isEmpty else { return }

    if isPhraseClosed && !closesPhrase { earlier.append(phrase) }
    phrase = text
    isPhraseClosed = closesPhrase
  }
}
