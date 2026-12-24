import '../speech_failure.dart';
import '../speech_options.dart';
import '../speech_permission.dart';
import '../wake/wake_handlers.dart';
import '../wake/wake_listen.dart';
import '../wake/wake_request.dart';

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

  /// [options] come resolved: every field but
  /// [SpeechOptions.maskOffensiveWords] is set.
  Future<void> listen({
    required String localeId,
    required SpeechOptions options,
    required SpeechWordsListener onWords,
    required void Function(SpeechFailure failure) onFailure,
    required void Function() onDone,
    void Function()? onOpen,
    void Function(double level)? onLevel,
  });

  Future<void> stop();

  Future<void> cancel();

  Future<bool> isWakeSupported(String localeId);

  Future<WakeListen> wake({
    required WakeRequest request,
    required WakeHandlers handlers,
  });
}
