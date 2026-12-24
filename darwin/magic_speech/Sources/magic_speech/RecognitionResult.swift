import Foundation
import Speech

// How a listen and a wake read what the system's recogniser says.

extension SFSpeechRecognitionResult {
  /// Whether the phrase is over. The recogniser may go on with the next one.
  var closesPhrase: Bool { isFinal || speechRecognitionMetadata != nil }

  /// The place of the phrase in the audio of the request, nil when the system
  /// did not say: partial results often carry only zeros.
  var time: ClosedRange<TimeInterval>? {
    let segments = bestTranscription.segments
    guard let first = segments.first, let last = segments.last,
      last.timestamp + last.duration > first.timestamp
    else { return nil }

    return first.timestamp...(last.timestamp + last.duration)
  }
}

extension Transcript {
  /// Whether this version of the system marks the results that close a phrase.
  static var systemMarksPhrases: Bool {
    if #available(iOS 18.0, macOS 15.0, *) { return true }

    return false
  }
}

extension Error {
  /// Whether the recogniser only says that nobody spoke.
  var meansNothingHeard: Bool {
    let error = self as NSError

    return error.domain == "kAFAssistantErrorDomain" && error.code == 1110
  }
}
