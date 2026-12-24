import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';

import 'support/fake_speech_platform.dart';

/// Every field set, none of them as built in.
const SpeechOptions _every = SpeechOptions(
  listenFor: Duration(seconds: 30),
  pauseFor: Duration(seconds: 2),
  endOnSilence: false,
  hints: <String>['magic', 'crumbs'],
  punctuation: true,
  task: SpeechTask.search,
  maskOffensiveWords: true,
  otherAudio: OtherAudio.duck,
  bluetooth: false,
  haptics: true,
);

/// Every field set, none of them as in [_every].
const SpeechOptions _other = SpeechOptions(
  listenFor: Duration(seconds: 10),
  pauseFor: Duration(seconds: 1),
  endOnSilence: true,
  hints: <String>['tapir'],
  punctuation: false,
  task: SpeechTask.confirmation,
  maskOffensiveWords: false,
  otherAudio: OtherAudio.mix,
  bluetooth: true,
  haptics: false,
);

void main() {
  test('leaves every field unset', () {
    const SpeechOptions options = SpeechOptions();

    expect(<Object?>[
      options.listenFor,
      options.pauseFor,
      options.endOnSilence,
      options.hints,
      options.punctuation,
      options.task,
      options.maskOffensiveWords,
      options.otherAudio,
      options.bluetooth,
      options.haptics,
    ], everyElement(isNull));
  });

  test('builtIn sets every field but maskOffensiveWords', () {
    expect(
      SpeechOptions.builtIn,
      const SpeechOptions(
        listenFor: Duration(seconds: 60),
        pauseFor: Duration(seconds: 4),
        endOnSilence: true,
        hints: <String>[],
        punctuation: false,
        task: SpeechTask.dictation,
        otherAudio: OtherAudio.pause,
        bluetooth: true,
        haptics: false,
      ),
    );
    expect(SpeechOptions.builtIn.maskOffensiveWords, isNull);
  });

  test('copyWith replaces the named fields only', () {
    expect(_every.copyWith(), _every);
    expect(
      _every.copyWith(
        listenFor: _other.listenFor,
        pauseFor: _other.pauseFor,
        endOnSilence: _other.endOnSilence,
        hints: _other.hints,
        punctuation: _other.punctuation,
        task: _other.task,
        maskOffensiveWords: _other.maskOffensiveWords,
        otherAudio: _other.otherAudio,
        bluetooth: _other.bluetooth,
        haptics: _other.haptics,
      ),
      _other,
    );

    final SpeechOptions changed = _every.copyWith(punctuation: false);
    expect(changed.punctuation, isFalse);
    expect(changed.hints, _every.hints);
    expect(changed.task, _every.task);
  });

  test('mergedWith takes every field the other sets, else keeps its own', () {
    expect(_every.mergedWith(_other), _other);
    expect(_every.mergedWith(null), _every);
    expect(_every.mergedWith(const SpeechOptions()), _every);
    expect(
      _every.mergedWith(const SpeechOptions(haptics: false)),
      _every.copyWith(haptics: false),
    );
  });

  test('is equal by value, the hints by their content', () {
    final SpeechOptions copy = _every.copyWith(
      hints: List<String>.of(_every.hints!),
    );

    expect(copy, _every);
    expect(copy.hashCode, _every.hashCode);

    for (final SpeechOptions changed in <SpeechOptions>[
      _every.copyWith(listenFor: _other.listenFor),
      _every.copyWith(pauseFor: _other.pauseFor),
      _every.copyWith(endOnSilence: _other.endOnSilence),
      _every.copyWith(hints: <String>['crumbs', 'magic']),
      _every.copyWith(punctuation: _other.punctuation),
      _every.copyWith(task: _other.task),
      _every.copyWith(maskOffensiveWords: _other.maskOffensiveWords),
      _every.copyWith(otherAudio: _other.otherAudio),
      _every.copyWith(bluetooth: _other.bluetooth),
      _every.copyWith(haptics: _other.haptics),
    ]) {
      expect(changed, isNot(_every));
    }
  });

  // One test, since the recogniser behind the facade lives on across tests and
  // is bound to the zone of the first one.
  testWidgets('each option reaches the phone: built in, default, then call', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final FakeSpeechPlatform phone = FakeSpeechPlatform(
      tester.binding.defaultBinaryMessenger,
    );

    Future<Map<Object?, Object?>> listen([SpeechOptions? options]) async {
      await Speech.listen(
        localeId: 'tr_TR',
        onWords: (_, _) {},
        onFailure: (_) {},
        onDone: () {},
        options: options,
      );
      final Map<Object?, Object?> arguments =
          Map<Object?, Object?>.of(phone.listens.last)
            ..remove('id')
            ..remove('localeId');
      await Speech.cancel();

      return arguments;
    }

    const Map<String, Object?> every = <String, Object?>{
      'listenFor': 30000,
      'pauseFor': 2000,
      'endOnSilence': false,
      'hints': <String>['magic', 'crumbs'],
      'punctuation': true,
      'task': 'search',
      'maskOffensiveWords': true,
      'otherAudio': 'duck',
      'bluetooth': false,
      'haptics': true,
      'levels': false,
    };

    try {
      expect(await listen(), <String, Object?>{
        'listenFor': 60000,
        'pauseFor': 4000,
        'endOnSilence': true,
        'hints': <String>[],
        'punctuation': false,
        'task': 'dictation',
        'maskOffensiveWords': null,
        'otherAudio': 'pause',
        'bluetooth': true,
        'haptics': false,
        'levels': false,
      });

      Speech.defaults = _every;
      expect(await listen(), every);

      expect(await listen(_other), <String, Object?>{
        'listenFor': 10000,
        'pauseFor': 1000,
        'endOnSilence': true,
        'hints': <String>['tapir'],
        'punctuation': false,
        'task': 'confirmation',
        'maskOffensiveWords': false,
        'otherAudio': 'mix',
        'bluetooth': true,
        'haptics': false,
        'levels': false,
      });

      expect(
        await listen(const SpeechOptions(punctuation: false)),
        <String, Object?>{...every, 'punctuation': false},
      );
    } finally {
      Speech.defaults = const SpeechOptions();
      debugDefaultTargetPlatformOverride = null;
      phone.remove();
    }
  });
}
