import Speech

/// What the app chose for a listen or a wake, as the channel brings it.
///
/// `maskOffensiveWords` is left out: Apple's recogniser has no such setting.
/// `endOnSilence` and `pauseFor` are kept by Dart.
struct SpeechSettings {
  enum Task: String {
    case dictation, search, confirmation
  }

  /// What happens to the sound of other apps. It has no meaning on macOS, where
  /// a microphone leaves other apps alone.
  enum OtherAudio: String {
    case pause, duck, mix
  }

  /// Apple refuses to be told more expected phrases than this.
  private static let mostHints = 100

  let otherAudio: OtherAudio
  let bluetooth: Bool
  let haptics: Bool

  private let hints: [String]
  private let punctuation: Bool
  private let task: Task

  init(_ arguments: [String: Any]) {
    otherAudio = OtherAudio(rawValue: arguments["otherAudio"] as! String)!
    bluetooth = arguments["bluetooth"] as! Bool
    haptics = arguments["haptics"] as! Bool

    // The phrases of a wake come first, so that no number of hints cuts them.
    hints = (arguments["phrases"] as! [String]? ?? []) + (arguments["hints"] as! [String])
    punctuation = arguments["punctuation"] as! Bool
    task = Task(rawValue: arguments["task"] as! String)!
  }

  /// The only place that makes a request, so none exists that may leave the
  /// device.
  func makeRequest() -> SFSpeechAudioBufferRecognitionRequest {
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    request.contextualStrings = Array(hints.prefix(SpeechSettings.mostHints))
    if #available(iOS 16.0, macOS 13.0, *) { request.addsPunctuation = punctuation }
    switch task {
    case .dictation: request.taskHint = .dictation
    case .search: request.taskHint = .search
    case .confirmation: request.taskHint = .confirmation
    }

    return request
  }
}
