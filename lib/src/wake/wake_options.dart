import 'package:flutter/foundation.dart';

/// How a wake listen decides, and when a command ends.
///
/// All of it is honoured on every platform that supports a wake listen.
@immutable
class WakeOptions {
  const WakeOptions({
    this.silence = const Duration(milliseconds: 700),
    this.commandWithin = const Duration(seconds: 4),
    this.commandFor = const Duration(seconds: 20),
    this.eager = true,
    this.strict = false,
    this.aliases = const <String, List<String>>{},
  });

  /// How long a silence after the last word ends the command. The phone
  /// measures it, best effort in a noisy room.
  final Duration silence;

  /// How long the wake waits for a command after the phrase alone. Without a
  /// word in that time the command is empty.
  final Duration commandWithin;

  /// The longest a call lasts, from the moment the phrase was heard. The words
  /// so far are the command then.
  final Duration commandFor;

  /// Whether the first letters of the name are enough to wake ("Hey kal" for
  /// "Hey Kalem"), at least three. It wakes sooner and is dismissed more often.
  /// Has no effect on a phrase of one word.
  final bool eager;

  /// Whether the final text must hold the whole phrase where it was first
  /// heard. False lets the name alone confirm it, which forgives a misheard
  /// opener and wakes a little more often by mistake.
  final bool strict;

  /// Other whole spellings of a phrase, keyed by the phrase as it is given to
  /// `Speech.wake`: `{'Hey Kalem': ['Ey Kalem']}`. For a phrase the phone
  /// tends to write differently. A key that is no phrase of the wake has no
  /// effect.
  final Map<String, List<String>> aliases;

  @override
  bool operator ==(Object other) {
    return other is WakeOptions &&
        other.silence == silence &&
        other.commandWithin == commandWithin &&
        other.commandFor == commandFor &&
        other.eager == eager &&
        other.strict == strict &&
        other.aliases.length == aliases.length &&
        aliases.entries.every(
          (MapEntry<String, List<String>> entry) =>
              listEquals(other.aliases[entry.key], entry.value),
        );
  }

  @override
  int get hashCode => Object.hash(
    silence,
    commandWithin,
    commandFor,
    eager,
    strict,
    Object.hashAllUnordered(
      aliases.entries.map(
        (MapEntry<String, List<String>> entry) =>
            Object.hash(entry.key, Object.hashAll(entry.value)),
      ),
    ),
  );
}
