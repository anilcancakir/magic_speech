import 'package:flutter/foundation.dart';

import '../speech_options.dart';
import 'wake_options.dart';

/// What one `Speech.wake` asked for.
@immutable
class WakeRequest {
  /// Throws an [ArgumentError] without a phrase, and for a phrase or an alias
  /// that holds no letter or digit: nothing could ever match it.
  WakeRequest({
    required List<String> phrases,
    required this.localeId,
    required this.options,
    required this.speech,
  }) : phrases = List<String>.unmodifiable(phrases) {
    if (phrases.isEmpty) {
      throw ArgumentError.value(phrases, 'phrases', 'must not be empty');
    }

    for (final String spelling in spellings) {
      if (_letterOrDigit.hasMatch(spelling)) continue;

      throw ArgumentError.value(
        spelling,
        'phrases',
        'must hold a letter or digit',
      );
    }
  }

  static final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// The phrases waited for.
  final List<String> phrases;

  /// The locale they are spoken in.
  final String localeId;

  /// How the wake decides.
  final WakeOptions options;

  /// How the microphone and the recogniser run, resolved against
  /// `Speech.defaults` and the built-in values.
  final SpeechOptions speech;

  /// Every phrase, each followed by its aliases.
  List<String> get spellings => <String>[
    for (final String phrase in phrases) ...<String>[
      phrase,
      ...?options.aliases[phrase],
    ],
  ];
}
