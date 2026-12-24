/// On-device speech to text for dictation on Android, iOS and macOS.
///
/// `Speech` opens the microphone and hands over the words as the phone itself
/// recognises them; `Speech.fake` stands in for the phone in a test.
library;

export 'src/facades/fake_speech.dart';
export 'src/facades/speech.dart';
export 'src/recognisers/speech_recogniser.dart' show SpeechWordsListener;
export 'src/speech_failure.dart';
export 'src/speech_options.dart';
export 'src/speech_permission.dart';
