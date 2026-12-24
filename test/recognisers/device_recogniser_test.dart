import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic/magic.dart' show MagicPlatform;
import 'package:magic_speech/src/recognisers/device_recogniser.dart';
import 'package:magic_speech/src/speech_failure.dart';
import 'package:magic_speech/src/speech_options.dart';
import 'package:magic_speech/src/speech_permission.dart';
import 'package:magic_speech/src/wake/wake_handlers.dart';
import 'package:magic_speech/src/wake/wake_listen.dart';
import 'package:magic_speech/src/wake/wake_options.dart';
import 'package:magic_speech/src/wake/wake_request.dart';

import '../support/fake_speech_platform.dart';

/// Longer than a closed listen waits for its last words.
const Duration _afterTheLastWords = Duration(seconds: 3);

void main() {
  final TestWidgetsFlutterBinding binding =
      TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSpeechPlatform phone;
  late DeviceRecogniser recogniser;
  late List<String> heard;

  Future<void> listen({
    String name = 'first',
    String localeId = 'tr_TR',
    void Function(String words, bool isFinal)? onWords,
    void Function()? onDone,
    void Function(SpeechFailure failure)? onFailure,
    void Function()? onOpen,
    void Function(double level)? onLevel,
    SpeechOptions? options,
  }) {
    return recogniser.listen(
      localeId: localeId,
      options: SpeechOptions.builtIn.mergedWith(options),
      onOpen: onOpen,
      onLevel: onLevel,
      onWords:
          onWords ??
          (String words, bool isFinal) =>
              heard.add('$name $words${isFinal ? ' (final)' : ''}'),
      onFailure:
          onFailure ??
          (SpeechFailure failure) => heard.add('$name ${failure.name}'),
      onDone: onDone ?? () => heard.add('$name done'),
    );
  }

  Future<WakeListen> wake({
    WakeOptions options = const WakeOptions(),
    SpeechOptions? speech,
    void Function(double level)? onLevel,
  }) {
    return recogniser.wake(
      request: WakeRequest(
        phrases: <String>['Hey Kalem', 'Hey Defter'],
        localeId: 'tr_TR',
        options: options,
        speech: SpeechOptions.builtIn.mergedWith(speech),
      ),
      handlers: WakeHandlers(
        onWake: (_) => heard.add('wake'),
        onCommand: (_) => heard.add('command'),
        onFailure: (SpeechFailure failure) => heard.add('wake ${failure.name}'),
        onLevel: onLevel,
      ),
    );
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    phone = FakeSpeechPlatform(binding.defaultBinaryMessenger);
    recogniser = DeviceRecogniser();
    heard = <String>[];
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    phone.remove();
  });

  /// Sends the message the engine sends, so the binding fills in the states
  /// between the last one and [state].
  Future<void> appBecomes(AppLifecycleState state) async {
    await binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
      null,
    );
  }

  /// Runs [body] in fake time. `testWidgets` checks the platform override
  /// before `tearDown` runs, so it is put back here. Whatever [body] did, no
  /// listen may report twice, so time runs on after it.
  void testListen(
    String description,
    Future<void> Function(WidgetTester) body,
  ) {
    testWidgets(description, (WidgetTester tester) async {
      try {
        await body(tester);
        final List<String> atTheEnd = List<String>.of(heard);
        await recogniser.cancel();
        await tester.pump(const Duration(minutes: 2));
        expect(heard, atTheEnd);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        await appBecomes(AppLifecycleState.resumed);
      }
    });
  }

  group('off the phone', () {
    Future<void> expectUnsupported() async {
      expect(await recogniser.isSupported('en_US'), isFalse);
      expect(await recogniser.isWakeSupported('en_US'), isFalse);
      expect(await recogniser.hasPermission(), isFalse);
      expect(await recogniser.prepare(), SpeechPermission.unavailable);

      await listen();
      await recogniser.stop();
      await recogniser.cancel();
      expect((await wake()).state.value, WakeState.ended);

      expect(heard, <String>['first unavailable', 'wake unavailable']);
      expect(phone.calls, isEmpty);
      expect(phone.resets, 0);
    }

    for (final TargetPlatform platform in <TargetPlatform>[
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.fuchsia,
    ]) {
      test('${platform.name} is unsupported and opens no channel', () async {
        debugDefaultTargetPlatformOverride = platform;

        await expectUnsupported();
      });
    }

    // flutter-tvos reports an Apple TV as iOS, and builds no native half there.
    test('tvOS is unsupported and opens no channel', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      MagicPlatform.debugTvOSOverride = true;
      addTearDown(() => MagicPlatform.debugTvOSOverride = null);

      await expectUnsupported();
    });

    // A browser on a phone reports the phone as its platform.
    test('the web is unsupported and opens no channel', () async {
      recogniser = DeviceRecogniser(isWeb: true);

      await expectUnsupported();
    });
  });

  // A hot restart replaces the Dart side while the native one, and a microphone
  // it opened, live on.
  group('a new Dart side', () {
    test('closes what the old one left open before anything else', () async {
      phone.gates['reset'] = Completer<void>();
      final Future<bool> supported = recogniser.isSupported('en_US');
      await pumpEventQueue();
      expect(phone.resets, 1);
      expect(phone.calls, isEmpty);

      phone.gates['reset']!.complete();
      expect(await supported, isTrue);
      await recogniser.hasPermission();
      expect(phone.resets, 1);
    });

    testListen('never repeats an id of the old one', (_) async {
      await listen();
      final int old = phone.lastId;
      await recogniser.cancel();
      recogniser = DeviceRecogniser();
      await listen();

      expect(phone.lastId, greaterThan(old));
    });
  });

  group('isSupported', () {
    for (final TargetPlatform platform in <TargetPlatform>[
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    ]) {
      test('passes on what ${platform.name} says about the locale', () async {
        debugDefaultTargetPlatformOverride = platform;

        expect(await recogniser.isSupported('tr_TR'), isTrue);

        phone.supported = false;
        expect(await recogniser.isSupported('en_US'), isFalse);

        expect(phone.methods, <String>['isSupported', 'isSupported']);
        expect(phone.calls.last.arguments, 'en_US');
      });
    }

    test('is false where the native half is missing', () async {
      phone.remove();

      expect(await recogniser.isSupported('en_US'), isFalse);
    });

    test('is false when the platform cannot tell', () async {
      phone.broken = 'isSupported';

      expect(await recogniser.isSupported('en_US'), isFalse);
    });
  });

  group('isWakeSupported', () {
    for (final TargetPlatform platform in <TargetPlatform>[
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    ]) {
      test('passes on what ${platform.name} says about the locale', () async {
        debugDefaultTargetPlatformOverride = platform;
        expect(await recogniser.isWakeSupported('tr_TR'), isTrue);

        phone.wakeSupported = false;
        expect(await recogniser.isWakeSupported('en_US'), isFalse);
        expect(phone.calls.last.method, 'isWakeSupported');
        expect(phone.calls.last.arguments, 'en_US');
      });
    }

    test('is false where the native half does not know the call', () async {
      phone.unknown.add('isWakeSupported');

      expect(await recogniser.isWakeSupported('tr_TR'), isFalse);
      expect(await recogniser.isSupported('tr_TR'), isTrue);
    });

    test('is false when the platform cannot tell', () async {
      phone.broken = 'isWakeSupported';

      expect(await recogniser.isWakeSupported('tr_TR'), isFalse);
    });
  });

  group('wake', () {
    testListen('checks the locale, then the permission, then opens', (_) async {
      final WakeListen listening = await wake(
        options: const WakeOptions(
          silence: Duration(milliseconds: 900),
          aliases: <String, List<String>>{
            'Hey Kalem': <String>['Ey Kalem', 'Hay Kalem'],
          },
        ),
      );

      expect(phone.methods, <String>['isWakeSupported', 'prepare', 'wake']);
      expect(phone.calls.first.arguments, 'tr_TR');
      expect(phone.wakes.single, <String, Object?>{
        'id': phone.lastWakeId,
        'localeId': 'tr_TR',
        'phrases': <String>['Hey Kalem', 'Ey Kalem', 'Hay Kalem', 'Hey Defter'],
        'silence': 900,
        'hints': <String>[],
        'punctuation': false,
        'task': 'dictation',
        'maskOffensiveWords': null,
        'otherAudio': 'pause',
        'bluetooth': true,
        'haptics': false,
        'levels': false,
      });
      await listening.stop();
    });

    testListen('sends the speech options it was given', (_) async {
      final WakeListen listening = await wake(
        onLevel: (_) {},
        speech: const SpeechOptions(
          hints: <String>['Ankara'],
          punctuation: true,
          task: SpeechTask.search,
          maskOffensiveWords: true,
          otherAudio: OtherAudio.duck,
          bluetooth: false,
          haptics: true,
        ),
      );

      expect(
        phone.wakes.single,
        allOf(<Matcher>[
          containsPair('hints', <String>['Ankara']),
          containsPair('punctuation', true),
          containsPair('task', 'search'),
          containsPair('maskOffensiveWords', true),
          containsPair('otherAudio', 'duck'),
          containsPair('bluetooth', false),
          containsPair('haptics', true),
          containsPair('levels', true),
        ]),
      );
      await listening.stop();
    });

    testListen('shares the ids of the listens', (_) async {
      await listen();
      await phone.words('bir', isFinal: true);
      final WakeListen listening = await wake();

      expect(phone.lastWakeId, greaterThan(phone.lastId));
      await listening.stop();
    });

    testListen('fails where the phone does not support it', (_) async {
      phone.wakeSupported = false;

      expect((await wake()).state.value, WakeState.ended);

      expect(heard, <String>['wake unavailable']);
      expect(phone.methods, <String>['isWakeSupported']);
    });

    testListen('fails where the native half does not know it', (_) async {
      phone.unknown.add('isWakeSupported');

      await wake();

      expect(heard, <String>['wake unavailable']);
    });

    for (final (String permission, String failure) in <(String, String)>[
      ('denied', 'permissionDenied'),
      ('unavailable', 'unavailable'),
      ('interrupted', 'interrupted'),
    ]) {
      testListen('fails with $failure when prepare answers $permission', (
        _,
      ) async {
        phone.permission = permission;

        await wake();

        expect(heard, <String>['wake $failure']);
        expect(phone.wakes, isEmpty);
      });
    }

    for (final String code in <String>['unavailable', 'error']) {
      testListen('maps the error $code of the phone as a listen does', (
        _,
      ) async {
        phone
          ..broken = 'wake'
          ..errorCode = code;

        await wake();

        expect(heard, <String>[
          code == 'unavailable' ? 'wake unavailable' : 'wake interrupted',
        ]);
      });
    }
  });

  group('permission', () {
    test('hasPermission reads it and asks nothing', () async {
      phone.permitted = false;
      expect(await recogniser.hasPermission(), isFalse);

      phone.permitted = true;
      expect(await recogniser.hasPermission(), isTrue);
      expect(phone.methods, everyElement('hasPermission'));
    });

    for (final SpeechPermission permission in SpeechPermission.values) {
      test('prepare passes on ${permission.name}', () async {
        phone.permission = permission.name;

        expect(await recogniser.prepare(), permission);
      });
    }

    test('two calls at once ask once', () async {
      phone.gates['prepare'] = Completer<void>();
      final Future<SpeechPermission> first = recogniser.prepare();
      final Future<SpeechPermission> second = recogniser.prepare();
      phone.gates['prepare']!.complete();

      expect(await first, SpeechPermission.granted);
      expect(await second, SpeechPermission.granted);
      expect(phone.methods, <String>['prepare']);
    });
  });

  group('listen', () {
    testListen('checks the locale, then the permission, then opens', (_) async {
      await listen();

      expect(phone.methods, <String>['isSupported', 'prepare', 'listen']);
      expect(phone.listens.single, <String, Object?>{
        'id': phone.lastId,
        'localeId': 'tr_TR',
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
    });

    testListen('takes an empty partial result for silence', (
      WidgetTester tester,
    ) async {
      await listen();
      await phone.words('hello');
      await tester.pump(const Duration(seconds: 3));
      await phone.words('');
      expect(heard, <String>['first hello']);

      await tester.pump(const Duration(seconds: 1));
      expect(phone.calls.last.method, 'stop');
    });

    // iOS sends the words before it again with every empty partial result.
    testListen('takes the same words once more for silence', (
      WidgetTester tester,
    ) async {
      await listen();
      await phone.words('hello');
      await tester.pump(const Duration(seconds: 3));
      await phone.words('hello');

      await tester.pump(const Duration(seconds: 1));
      expect(phone.calls.last.method, 'stop');
      expect(heard, <String>['first hello']);
    });

    testListen('refuses an unsupported locale and asks no permission', (
      _,
    ) async {
      phone.supported = false;

      await listen();

      expect(heard, <String>['first unavailable']);
      expect(phone.methods, <String>['isSupported']);
    });

    testListen('fails with permissionDenied after a refusal', (_) async {
      phone.permission = 'denied';

      await listen();

      expect(heard, <String>['first permissionDenied']);
      expect(phone.listens, isEmpty);
    });

    for (final String reason in <String>['unavailable', 'interrupted']) {
      testListen('fails with $reason when prepare answers it', (_) async {
        phone.permission = reason;

        await listen();

        expect(heard, <String>['first $reason']);
        expect(phone.listens, isEmpty);
      });
    }

    for (final String method in <String>['isSupported', 'prepare', 'listen']) {
      testListen('turns a platform error in $method into interrupted', (
        _,
      ) async {
        phone.broken = method;

        await listen();

        expect(heard, <String>['first interrupted']);
      });
    }

    testListen('fails with unavailable when the phone names the locale', (
      _,
    ) async {
      phone
        ..broken = 'listen'
        ..errorCode = 'unavailable';

      await listen();

      expect(heard, <String>['first unavailable']);
    });

    test('fails with unavailable without a native half', () async {
      phone.remove();

      await listen();

      expect(heard, <String>['first unavailable']);
    });

    testListen('delivers the words, then ends once', (_) async {
      await listen();
      await phone.words('hello');
      await phone.words('hello there', isFinal: true);
      await phone.end();

      expect(heard, <String>[
        'first hello',
        'first hello there (final)',
        'first done',
      ]);
    });

    testListen('keeps the words when the final result is empty', (_) async {
      await listen();
      await phone.words('hello');
      await phone.words('', isFinal: true);

      expect(heard, <String>[
        'first hello',
        'first hello (final)',
        'first done',
      ]);
    });

    testListen('makes partial words final when nothing matched after them', (
      _,
    ) async {
      await listen();
      await phone.words('hello');
      await phone.end();

      expect(heard, <String>[
        'first hello',
        'first hello (final)',
        'first done',
      ]);
    });

    testListen('fails with nothingHeard when it closes without a word', (
      _,
    ) async {
      await listen();
      await phone.end();

      expect(heard, <String>['first nothingHeard']);
    });

    for (final SpeechFailure failure in <SpeechFailure>[
      SpeechFailure.permissionDenied,
      SpeechFailure.unavailable,
      SpeechFailure.interrupted,
    ]) {
      testListen('ends with ${failure.name}, once', (_) async {
        await listen();
        await phone.words('hello');
        await phone.end(failure: failure.name);
        await phone.end();

        expect(heard, <String>['first hello', 'first ${failure.name}']);
      });
    }

    testListen('drops a late report that carries an old id', (_) async {
      await listen();
      final int old = phone.lastId;
      await phone.words('one', isFinal: true);
      await listen(name: 'second');
      heard.clear();

      await phone.words('late', id: old);
      await phone.words('late', id: old, isFinal: true);
      await phone.end(id: old, failure: 'interrupted');
      expect(heard, isEmpty);

      await phone.words('two', isFinal: true);
      expect(heard, <String>['second two (final)', 'second done']);
    });

    testListen('may be started from the onDone of another', (_) async {
      late Future<void> next;
      await listen(onDone: () => next = listen(name: 'second'));
      await phone.words('one', isFinal: true);
      await next;
      await phone.words('two', isFinal: true);

      expect(heard, <String>[
        'first one (final)',
        'second two (final)',
        'second done',
      ]);
    });

    // The channel would otherwise send the error to the native half, which has
    // no use for it, and the app would never see it.
    testListen('leaves an error of the app to the app', (_) async {
      final List<Object> errors = <Object>[];
      await listen(onWords: (_, _) => throw StateError('in the app'));

      await runZonedGuarded(
        () => phone.words('hello'),
        (Object error, _) => errors.add(error),
      );

      expect(errors, <Matcher>[isStateError]);
    });

    testListen('ends even when the app throws on the final words', (_) async {
      final List<Object> errors = <Object>[];
      await listen(onWords: (_, _) => throw StateError('in the app'));

      await runZonedGuarded(
        () => phone.words('hello', isFinal: true),
        (Object error, _) => errors.add(error),
      );

      expect(errors, <Matcher>[isStateError]);
      expect(heard, <String>['first done']);
    });

    testListen('goes on after the app throws on partial words', (_) async {
      await listen(
        onWords: (String words, bool isFinal) {
          heard.add(words);
          if (!isFinal) throw StateError('in the app');
        },
      );

      await runZonedGuarded(() => phone.words('hello'), (_, _) {});
      await phone.end();

      expect(heard, <String>['hello', 'hello', 'first done']);
    });

    testListen('is over even when the app throws from onDone', (_) async {
      await listen(onDone: () => throw StateError('in the app'));
      await runZonedGuarded(() => phone.words('one', isFinal: true), (_, _) {});

      await listen(name: 'second');
      await phone.words('two', isFinal: true);

      expect(heard, <String>[
        'first one (final)',
        'second two (final)',
        'second done',
      ]);
    });
  });

  group('time', () {
    testListen('a silence closes the microphone and keeps the words', (
      WidgetTester tester,
    ) async {
      await listen();
      await tester.pump(const Duration(seconds: 3));
      await phone.words('hello');
      await tester.pump(const Duration(seconds: 3));
      expect(phone.methods, isNot(contains('stop')));

      await tester.pump(const Duration(seconds: 1));
      expect(phone.calls.last.method, 'stop');
      expect(phone.calls.last.arguments, phone.lastId);

      await phone.words('hello there', isFinal: true);
      expect(heard, <String>[
        'first hello',
        'first hello there (final)',
        'first done',
      ]);
    });

    testListen('a silence from the start ends with nothingHeard', (
      WidgetTester tester,
    ) async {
      await listen();
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(_afterTheLastWords);

      expect(phone.methods.sublist(3), <String>['stop', 'cancel']);
      expect(heard, <String>['first nothingHeard']);
    });

    testListen('listenFor closes a listen that never pauses', (
      WidgetTester tester,
    ) async {
      await listen(
        options: const SpeechOptions(listenFor: Duration(seconds: 5)),
      );
      await tester.pump(const Duration(seconds: 3));
      await phone.words('hello');
      await tester.pump(const Duration(seconds: 2));
      expect(phone.calls.last.method, 'stop');

      await phone.end();
      expect(heard.sublist(1), <String>['first hello (final)', 'first done']);
    });

    testListen('pauseFor is the silence that closes the microphone', (
      WidgetTester tester,
    ) async {
      await listen(
        options: const SpeechOptions(pauseFor: Duration(seconds: 2)),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(phone.methods, isNot(contains('stop')));

      await tester.pump(const Duration(seconds: 1));
      expect(phone.calls.last.method, 'stop');
    });

    testListen('no silence ends a listen with endOnSilence off', (
      WidgetTester tester,
    ) async {
      await listen(
        options: const SpeechOptions(
          endOnSilence: false,
          listenFor: Duration(seconds: 20),
        ),
      );
      await tester.pump(const Duration(seconds: 10));
      await phone.words('hello');
      await tester.pump(const Duration(seconds: 9));
      expect(phone.methods, isNot(contains('stop')));

      await tester.pump(const Duration(seconds: 1));
      expect(phone.calls.last.method, 'stop');

      await phone.end();
      expect(heard, <String>[
        'first hello',
        'first hello (final)',
        'first done',
      ]);
    });
  });

  group('onOpen', () {
    void open() => heard.add('open');

    testListen('runs once the phone answered, before any words', (
      WidgetTester tester,
    ) async {
      phone.gates['listen'] = Completer<void>();
      final Future<void> starting = listen(onOpen: open);
      await tester.pump();
      expect(heard, isEmpty);

      phone.gates['listen']!.complete();
      await starting;
      await phone.words('hello');

      expect(heard, <String>['open', 'first hello']);
    });

    testListen('never runs when the microphone stays closed', (_) async {
      phone.broken = 'listen';

      await listen(onOpen: open);

      expect(heard, <String>['first interrupted']);
    });

    for (final String leave in <String>['stop', 'cancel']) {
      testListen('never runs after a $leave while the microphone opens', (
        WidgetTester tester,
      ) async {
        phone.gates['listen'] = Completer<void>();
        final Future<void> starting = listen(onOpen: open);
        await tester.pump();

        leave == 'stop' ? await recogniser.stop() : await recogniser.cancel();
        phone.gates['listen']!.complete();
        await starting;

        expect(heard, leave == 'stop' ? <String>['first done'] : <String>[]);
      });
    }

    testListen('gives an error of the app to the caller and listens on', (
      WidgetTester tester,
    ) async {
      await expectLater(
        listen(onOpen: () => throw StateError('in the app')),
        throwsStateError,
      );

      await tester.pump(const Duration(seconds: 4));
      expect(phone.calls.last.method, 'stop');
    });
  });

  group('levels', () {
    void level(double level) => heard.add('level $level');

    testListen('are asked for only when the app takes them', (_) async {
      await listen();
      expect(phone.listens.last['levels'], isFalse);
      await phone.level(0.5);
      expect(heard, isEmpty);

      await listen(onLevel: level);
      expect(phone.listens.last['levels'], isTrue);
    });

    testListen('reach onLevel and do not hold the pause off', (
      WidgetTester tester,
    ) async {
      await listen(onLevel: level);
      await tester.pump(const Duration(seconds: 3));
      await phone.level(0.5);
      await tester.pump(const Duration(seconds: 1));

      expect(phone.calls.last.method, 'stop');
      expect(heard, <String>['level 0.5']);
    });

    testListen('never reach onLevel after the listen ended', (_) async {
      await listen(onLevel: level);
      final int old = phone.lastId;
      await phone.words('one', isFinal: true);
      await phone.level(0.5);

      await listen(name: 'second', onLevel: level);
      await phone.level(0.25, id: old);
      await phone.level(0.75);
      await recogniser.cancel();
      await phone.level(1);

      expect(heard, <String>['first one (final)', 'first done', 'level 0.75']);
    });
  });

  group('leaving the app', () {
    testListen('ends the listen with the words so far', (_) async {
      await listen();
      await phone.words('hello');
      await appBecomes(AppLifecycleState.inactive);
      expect(heard, <String>['first hello']);

      await appBecomes(AppLifecycleState.paused);

      expect(phone.calls.last.method, 'cancel');
      expect(heard, <String>[
        'first hello',
        'first hello (final)',
        'first done',
      ]);
    });

    testListen('while the microphone opens closes it again', (
      WidgetTester tester,
    ) async {
      phone.gates['listen'] = Completer<void>();
      final Future<void> starting = listen();
      await tester.pump();
      expect(phone.calls.last.method, 'listen');

      await appBecomes(AppLifecycleState.paused);
      phone.gates['listen']!.complete();
      await starting;

      expect(phone.calls.last.method, 'cancel');
      expect(heard, <String>['first nothingHeard']);
    });

    testListen('before the microphone opens leaves it closed', (_) async {
      await appBecomes(AppLifecycleState.paused);

      await listen();

      expect(phone.listens, isEmpty);
      expect(heard, <String>['first interrupted']);
    });
  });

  group('stop', () {
    testListen('closes the microphone and the final words still arrive', (
      _,
    ) async {
      await listen();
      await phone.words('hello');
      await recogniser.stop();
      expect(phone.calls.last.method, 'stop');
      expect(phone.calls.last.arguments, phone.lastId);
      expect(heard, <String>['first hello']);

      await phone.words('hello there', isFinal: true);

      expect(heard, <String>[
        'first hello',
        'first hello there (final)',
        'first done',
      ]);
    });

    testListen('makes the last words final when the phone sends no others', (
      WidgetTester tester,
    ) async {
      await listen();
      await phone.words('hello');
      await recogniser.stop();
      await tester.pump(_afterTheLastWords);

      expect(phone.calls.last.method, 'cancel');
      expect(heard, <String>[
        'first hello',
        'first hello (final)',
        'first done',
      ]);
    });

    testListen('ends with onDone when nothing was heard', (_) async {
      await listen();
      await recogniser.stop();
      await phone.end();

      expect(heard, <String>['first done']);
    });

    // Android reports ERROR_CLIENT when it is stopped before it is ready.
    testListen('keeps the words whatever the phone says afterwards', (_) async {
      await listen();
      await phone.words('hello');
      await recogniser.stop();
      await phone.end(failure: 'interrupted');

      expect(heard.sublist(1), <String>['first hello (final)', 'first done']);
    });

    testListen('twice stops once', (_) async {
      await listen();
      await recogniser.stop();
      await recogniser.stop();
      await phone.end();

      expect(
        phone.methods.where((String method) => method == 'stop'),
        hasLength(1),
      );
      expect(heard, <String>['first done']);
    });

    testListen('that fails on the platform ends the listen as interrupted', (
      _,
    ) async {
      phone.broken = 'stop';
      await listen();
      await recogniser.stop();

      expect(phone.calls.last.method, 'cancel');
      expect(heard, <String>['first interrupted']);
    });

    for (final String method in <String>['isSupported', 'prepare']) {
      testListen('during $method leaves the microphone closed', (
        WidgetTester tester,
      ) async {
        phone.gates[method] = Completer<void>();
        final Future<void> starting = listen();
        await tester.pump();
        expect(phone.calls.last.method, method);

        await recogniser.stop();
        expect(heard, <String>['first done']);

        phone.gates[method]!.complete();
        await starting;

        expect(phone.listens, isEmpty);
        expect(heard, <String>['first done']);
      });
    }

    testListen('while the microphone opens closes it again', (
      WidgetTester tester,
    ) async {
      phone.gates['listen'] = Completer<void>();
      final Future<void> starting = listen();
      await tester.pump();

      await recogniser.stop();
      phone.gates['listen']!.complete();
      await starting;
      await phone.words('hello', isFinal: true);

      expect(phone.calls.last.method, 'cancel');
      expect(phone.calls.last.arguments, phone.lastId);
      expect(heard, <String>['first done']);
    });

    testListen('does nothing without a listen', (_) async {
      await recogniser.stop();

      expect(phone.calls, isEmpty);
    });
  });

  group('cancel', () {
    testListen('lets nothing follow, not even what the phone reports late', (
      _,
    ) async {
      await listen();
      await phone.words('hello');
      await recogniser.cancel();
      await phone.words('hello there', isFinal: true);
      await phone.end(failure: 'interrupted');

      expect(phone.calls.last.method, 'cancel');
      expect(phone.calls.last.arguments, phone.lastId);
      expect(heard, <String>['first hello']);
    });

    testListen('drops the last words of a stopped listen', (_) async {
      await listen();
      await recogniser.stop();
      await recogniser.cancel();
      await phone.words('hello', isFinal: true);

      expect(phone.calls.last.method, 'cancel');
      expect(heard, isEmpty);
    });

    for (final String method in <String>['isSupported', 'prepare']) {
      testListen('during $method leaves the microphone closed', (
        WidgetTester tester,
      ) async {
        phone.gates[method] = Completer<void>();
        final Future<void> starting = listen();
        await tester.pump();
        expect(phone.calls.last.method, method);

        await recogniser.cancel();
        phone.gates[method]!.complete();
        await starting;

        expect(phone.calls.last.method, method);
        expect(heard, isEmpty);
      });
    }

    testListen('while the microphone opens closes it again', (
      WidgetTester tester,
    ) async {
      phone.gates['listen'] = Completer<void>();
      final Future<void> starting = listen();
      await tester.pump();

      await recogniser.cancel();
      phone.gates['listen']!.complete();
      await starting;
      await phone.words('hello', isFinal: true);

      expect(phone.calls.last.method, 'cancel');
      expect(heard, isEmpty);
    });

    testListen('from the final onWords leaves out onDone', (_) async {
      await listen(onWords: (_, _) => unawaited(recogniser.cancel()));
      await phone.words('hello', isFinal: true);

      expect(heard, isEmpty);
    });
  });

  group('a second listen', () {
    testListen('cancels the first quietly, then starts', (_) async {
      await listen();
      final int first = phone.lastId;
      await phone.words('one');
      phone.calls.clear();
      await listen(name: 'second', localeId: 'en_US');
      await phone.words('late', id: first, isFinal: true);
      await phone.words('two', isFinal: true);

      expect(phone.calls.first.method, 'cancel');
      expect(phone.calls.first.arguments, first);
      expect(phone.listens.single['localeId'], 'en_US');
      expect(phone.lastId, isNot(first));
      expect(heard, <String>['first one', 'second two (final)', 'second done']);
    });

    testListen('takes over from a stopped one', (_) async {
      await listen();
      final int first = phone.lastId;
      await recogniser.stop();
      await listen(name: 'second');
      await phone.words('one', id: first, isFinal: true);
      await phone.words('two', isFinal: true);

      expect(heard, <String>['second two (final)', 'second done']);
    });

    testListen('replaces one that is still starting', (_) async {
      final Future<void> first = listen();
      final Future<void> second = listen(name: 'second');
      await first;
      await second;
      await phone.words('two', isFinal: true);

      expect(phone.listens, hasLength(1));
      expect(heard, <String>['second two (final)', 'second done']);
    });

    testListen('fails when the first microphone cannot be closed', (_) async {
      await listen();
      phone.broken = 'cancel';
      await listen(name: 'second');
      phone.broken = null;

      expect(phone.listens, hasLength(1));
      expect(heard, <String>['second interrupted']);
    });
  });
}
