import '../speech_failure.dart';
import '../speech_permission.dart';

/// Receives the words of one listen.
///
/// [words] is everything heard so far, not only what is new. [isFinal] is true
/// at most once, on the last call.
typedef SpeechWordsListener = void Function(String words, bool isFinal);

/// What stands behind the `Speech` facade, which documents each member: the
/// phone, or a fake in a test.
abstract interface class SpeechRecogniser {
  Future<bool> isSupported(String localeId);

  Future<bool> hasPermission();

  Future<SpeechPermission> prepare();

  Future<void> listen({
    required String localeId,
    required SpeechWordsListener onWords,
    required void Function(SpeechFailure failure) onFailure,
    required void Function() onDone,
    required Duration listenFor,
    required Duration pauseFor,
  });

  Future<void> stop();

  Future<void> cancel();
}
