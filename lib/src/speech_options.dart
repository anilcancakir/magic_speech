import 'package:flutter/foundation.dart';

/// What the speech of a listen is for, which tunes how the phone recognises it.
/// iOS and macOS only.
enum SpeechTask { dictation, search, confirmation }

/// What other apps' sound does while the microphone is open. iOS only.
enum OtherAudio { pause, duck, mix }

/// How a listen is run.
///
/// A field left null is "not set here": the value of `Speech.defaults` counts
/// then, and after that the one of [builtIn].
@immutable
class SpeechOptions {
  const SpeechOptions({
    this.listenFor,
    this.pauseFor,
    this.endOnSilence,
    this.hints,
    this.punctuation,
    this.task,
    this.maskOffensiveWords,
    this.otherAudio,
    this.bluetooth,
    this.haptics,
  });

  /// The value of every field that neither a listen nor `Speech.defaults`
  /// sets.
  static const SpeechOptions builtIn = SpeechOptions(
    listenFor: Duration(seconds: 60),
    pauseFor: Duration(seconds: 4),
    endOnSilence: true,
    hints: <String>[],
    punctuation: false,
    task: SpeechTask.dictation,
    otherAudio: OtherAudio.pause,
    bluetooth: true,
    haptics: false,
  );

  /// The longest the microphone stays open. The phone may close it sooner.
  /// Built in: 60 seconds.
  final Duration? listenFor;

  /// How long a silence closes the microphone, the silence before the first
  /// word included. Has no effect while [endOnSilence] is false. Built in: 4
  /// seconds.
  final Duration? pauseFor;

  /// Whether a silence of [pauseFor] closes the microphone. False suits a
  /// button the person holds; [listenFor] still closes it. Built in: true.
  final bool? endOnSilence;

  /// Words and phrases the recogniser should expect. Best effort: iOS and macOS
  /// use at most 100, Android from version 13. Built in: none.
  final List<String>? hints;

  /// Whether the words come with punctuation. iOS 16, macOS 13 and Android 13
  /// or later, best effort on Android. Built in: false.
  final bool? punctuation;

  /// What the speech is for. iOS and macOS only. Built in:
  /// [SpeechTask.dictation].
  final SpeechTask? task;

  /// Whether offensive words are masked. Android 13 or later, best effort.
  /// Null, in [builtIn] too, keeps the phone's own default.
  final bool? maskOffensiveWords;

  /// What other apps' sound does while the microphone is open. iOS only. Built
  /// in: [OtherAudio.pause].
  final OtherAudio? otherAudio;

  /// Whether a Bluetooth headset's microphone may be used. iOS only. Built in:
  /// true.
  final bool? bluetooth;

  /// Whether haptics and system sounds play while the microphone is open. iOS
  /// only. Built in: false.
  final bool? haptics;

  /// A copy with the given fields replaced.
  SpeechOptions copyWith({
    Duration? listenFor,
    Duration? pauseFor,
    bool? endOnSilence,
    List<String>? hints,
    bool? punctuation,
    SpeechTask? task,
    bool? maskOffensiveWords,
    OtherAudio? otherAudio,
    bool? bluetooth,
    bool? haptics,
  }) {
    return SpeechOptions(
      listenFor: listenFor ?? this.listenFor,
      pauseFor: pauseFor ?? this.pauseFor,
      endOnSilence: endOnSilence ?? this.endOnSilence,
      hints: hints ?? this.hints,
      punctuation: punctuation ?? this.punctuation,
      task: task ?? this.task,
      maskOffensiveWords: maskOffensiveWords ?? this.maskOffensiveWords,
      otherAudio: otherAudio ?? this.otherAudio,
      bluetooth: bluetooth ?? this.bluetooth,
      haptics: haptics ?? this.haptics,
    );
  }

  /// These options with every field that [over] sets taken from it.
  SpeechOptions mergedWith(SpeechOptions? over) {
    return copyWith(
      listenFor: over?.listenFor,
      pauseFor: over?.pauseFor,
      endOnSilence: over?.endOnSilence,
      hints: over?.hints,
      punctuation: over?.punctuation,
      task: over?.task,
      maskOffensiveWords: over?.maskOffensiveWords,
      otherAudio: over?.otherAudio,
      bluetooth: over?.bluetooth,
      haptics: over?.haptics,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SpeechOptions &&
        other.listenFor == listenFor &&
        other.pauseFor == pauseFor &&
        other.endOnSilence == endOnSilence &&
        listEquals(other.hints, hints) &&
        other.punctuation == punctuation &&
        other.task == task &&
        other.maskOffensiveWords == maskOffensiveWords &&
        other.otherAudio == otherAudio &&
        other.bluetooth == bluetooth &&
        other.haptics == haptics;
  }

  @override
  int get hashCode => Object.hash(
    listenFor,
    pauseFor,
    endOnSilence,
    hints == null ? null : Object.hashAll(hints!),
    punctuation,
    task,
    maskOffensiveWords,
    otherAudio,
    bluetooth,
    haptics,
  );
}
