import 'package:flutter/foundation.dart';

/// Where a [WakeListen] stands.
enum WakeState {
  /// The microphone is being opened, again after it closed by itself too.
  opening,

  /// The microphone is open and no phrase was heard.
  waiting,

  /// A phrase was heard, and the command after it is awaited.
  woken,

  /// The microphone is closed until the app, a running `Speech.listen` or the
  /// person coming back to the app opens it again.
  paused,

  /// The microphone is closed for good.
  ended,
}

/// What `Speech.wake` hands over: one wait for a phrase, until [stop], a
/// failure or another `Speech.wake`.
///
/// Every method may be called in any state and more than once.
abstract interface class WakeListen {
  /// Where the wake stands. Its listeners run before the callback that belongs
  /// to the change.
  ValueListenable<WakeState> get state;

  /// Closes the microphone and drops a call under way, without a callback for
  /// it. Pause the wake while the app speaks its own answer, or it may hear
  /// itself.
  ///
  /// The wake stays paused until [resume], also when the person leaves the app
  /// and comes back.
  Future<void> pause();

  /// Opens the microphone again after [pause], and completes once it is open or
  /// the attempt failed. An attempt that fails is made twice more, a second
  /// apart, before the wake ends with `onFailure`. While the app is away or a
  /// `Speech.listen` runs, the wake opens after that.
  Future<void> resume();

  /// Closes the microphone and ends the wake. No callback follows.
  Future<void> stop();
}

/// The phrase that was heard, before the command after it is known.
@immutable
class WakeMatch {
  const WakeMatch({required this.phrase, required this.heard});

  /// The entry of `phrases` that fits, also when an alias matched.
  final String phrase;

  /// What the phone wrote, which may be cut or misheard ("Hey kal").
  final String heard;

  @override
  bool operator ==(Object other) =>
      other is WakeMatch && other.phrase == phrase && other.heard == heard;

  @override
  int get hashCode => Object.hash(phrase, heard);
}

/// What was said after a phrase.
@immutable
class WakeCommand {
  const WakeCommand({required this.phrase, required this.words});

  /// The entry of `phrases` that fits, also when an alias matched.
  final String phrase;

  /// The words after the phrase, empty when the phrase stood alone.
  final String words;

  @override
  bool operator ==(Object other) =>
      other is WakeCommand && other.phrase == phrase && other.words == words;

  @override
  int get hashCode => Object.hash(phrase, words);
}
