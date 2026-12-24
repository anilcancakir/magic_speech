import '../speech_failure.dart';
import 'wake_listen.dart';

/// The callbacks of one `Speech.wake`, which documents each of them.
class WakeHandlers {
  const WakeHandlers({
    required this.onWake,
    required this.onCommand,
    required this.onFailure,
    this.onWords,
    this.onDismiss,
    this.onLevel,
  });

  final void Function(WakeMatch match) onWake;
  final void Function(WakeCommand command) onCommand;
  final void Function(SpeechFailure failure) onFailure;
  final void Function(String words)? onWords;
  final void Function()? onDismiss;
  final void Function(double level)? onLevel;
}
