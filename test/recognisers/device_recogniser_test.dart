import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/src/recognisers/device_recogniser.dart';
import 'package:magic_speech/src/speech_failure.dart';
import 'package:magic_speech/src/speech_permission.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text_platform_interface/speech_to_text_platform_interface.dart';

import '../support/fake_speech_platform.dart';

const MethodChannel _onDevice = MethodChannel('magic_speech/on_device');

/// Longer than any listen waits for its last words.
const Duration _afterTheLastWords = Duration(seconds: 3);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late FakeSpeechPlatform phone;
  late DeviceRecogniser recogniser;
  late List<MethodCall> checks;
  late List<String> heard;
  late bool onDevice;

  Future<void> listen({
    String name = 'first',
    String localeId = 'tr_TR',
    void Function(String words, bool isFinal)? onWords,
    void Function()? onDone,
  }) {
    return recogniser.listen(
      localeId: localeId,
      onWords:
          onWords ??
          (String words, bool isFinal) =>
              heard.add('$name $words${isFinal ? ' (final)' : ''}'),
      onFailure: (SpeechFailure failure) => heard.add('$name ${failure.name}'),
      onDone: onDone ?? () => heard.add('$name done'),
      listenFor: const Duration(seconds: 60),
      pauseFor: const Duration(seconds: 4),
    );
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    phone = FakeSpeechPlatform();
    SpeechToTextPlatform.instance = phone;
    recogniser = DeviceRecogniser(SpeechToText.withMethodChannel());
    checks = <MethodCall>[];
    heard = <String>[];
    onDevice = true;
    messenger.setMockMethodCallHandler(_onDevice, (MethodCall call) async {
      checks.add(call);

      return onDevice;
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(_onDevice, null);
  });

  /// Runs [body] in fake time. `testWidgets` checks the platform override
  /// before `tearDown` runs, so it is put back here.
  void testListen(
    String description,
    Future<void> Function(WidgetTester) body,
  ) {
    testWidgets(description, (WidgetTester tester) async {
      try {
        await body(tester);
        await tester.pump(const Duration(minutes: 2));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  group('isSupported', () {
    for (final TargetPlatform platform in <TargetPlatform>[
      TargetPlatform.android,
      TargetPlatform.iOS,
    ]) {
      test('passes on what ${platform.name} says about the locale', () async {
        debugDefaultTargetPlatformOverride = platform;

        expect(await recogniser.isSupported('tr_TR'), isTrue);

        onDevice = false;
        expect(await recogniser.isSupported('en_US'), isFalse);

        expect(
          checks.map((MethodCall call) => (call.method, call.arguments)),
          <(String, Object?)>[
            ('isAvailable', 'tr_TR'),
            ('isAvailable', 'en_US'),
          ],
        );
        expect(phone.calls, isEmpty);
      });
    }

    for (final TargetPlatform platform in <TargetPlatform>[
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.fuchsia,
    ]) {
      test('is false on ${platform.name}, which is never asked', () async {
        debugDefaultTargetPlatformOverride = platform;

        expect(await recogniser.isSupported('en_US'), isFalse);
        expect(checks, isEmpty);
      });
    }

    test('is false where the native half is missing', () async {
      messenger.setMockMethodCallHandler(_onDevice, null);

      expect(await recogniser.isSupported('en_US'), isFalse);
    });
  });

  group('permission', () {
    test('hasPermission reads it and asks nothing', () async {
      phone.permitted = false;
      expect(await recogniser.hasPermission(), isFalse);

      phone.permitted = true;
      expect(await recogniser.hasPermission(), isTrue);
      expect(phone.calls, isNot(contains('initialize')));
    });

    test('prepare answers granted', () async {
      expect(await recogniser.prepare(), SpeechPermission.granted);
    });

    test('prepare answers denied after a refusal', () async {
      phone
        ..initialises = false
        ..permitted = false;

      expect(await recogniser.prepare(), SpeechPermission.denied);
    });

    // Once speech recognition is allowed, iOS initialises without looking at
    // the microphone permission.
    test(
      'prepare answers denied when only the microphone is refused',
      () async {
        phone.permitted = false;

        expect(await recogniser.prepare(), SpeechPermission.denied);
      },
    );

    test('prepare answers unavailable without a recogniser', () async {
      phone.initialises = false;

      expect(await recogniser.prepare(), SpeechPermission.unavailable);
    });

    test(
      'prepare answers unavailable when Android has no recogniser',
      () async {
        phone.initialiseError = 'recognizerNotAvailable';

        expect(await recogniser.prepare(), SpeechPermission.unavailable);
      },
    );

    test('prepare lets any other platform error through', () async {
      phone.initialiseError = 'unknown';

      await expectLater(
        recogniser.prepare(),
        throwsA(isA<PlatformException>()),
      );
    });

    test('two calls at once ask once', () async {
      phone.gate = Completer<void>();
      final Future<SpeechPermission> first = recogniser.prepare();
      final Future<SpeechPermission> second = recogniser.prepare();
      phone.gate!.complete();

      expect(await first, SpeechPermission.granted);
      expect(await second, SpeechPermission.granted);
      expect(
        phone.calls.where((String call) => call == 'initialize'),
        hasLength(1),
      );
    });

    test('is refused off the phone, which is not asked', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

      expect(await recogniser.hasPermission(), isFalse);
      expect(await recogniser.prepare(), SpeechPermission.unavailable);
      expect(phone.calls, isEmpty);
    });
  });

  group('listen', () {
    testListen('opens the microphone held to the device', (_) async {
      await listen();

      final SpeechListenOptions options = phone.listens.single;
      expect(options.onDevice, isTrue);
      expect(options.localeId, 'tr_TR');
      expect(options.partialResults, isTrue);
      expect(options.cancelOnError, isTrue);
      expect(options.listenMode, ListenMode.dictation);
      expect(options.listenFor, const Duration(seconds: 60));
      expect(options.pauseFor, const Duration(seconds: 4));
      expect(checks.single.arguments, 'tr_TR');
    });

    testListen('refuses an unsupported locale and asks no permission', (
      _,
    ) async {
      onDevice = false;

      await listen();

      expect(heard, <String>['first unavailable']);
      expect(phone.calls, isEmpty);
    });

    testListen('fails with permissionDenied after a refusal', (_) async {
      phone
        ..initialises = false
        ..permitted = false;

      await listen();

      expect(heard, <String>['first permissionDenied']);
      expect(phone.listens, isEmpty);
    });

    testListen('fails with unavailable when the phone cannot be prepared', (
      _,
    ) async {
      phone.initialises = false;

      await listen();

      expect(heard, <String>['first unavailable']);
    });

    testListen('fails with unavailable when the phone refuses to start', (
      _,
    ) async {
      phone.refuses = true;

      await listen();

      expect(heard, <String>['first unavailable']);
    });

    testListen('fails with unavailable when the microphone did not open', (
      _,
    ) async {
      phone.starts = false;

      await listen();

      expect(heard, <String>['first unavailable']);
    });

    testListen('delivers the words, then ends once', (
      WidgetTester tester,
    ) async {
      await listen();
      phone
        ..words('hello')
        ..words('hello there', isFinal: true)
        ..close(noResult: false);
      await tester.pump(_afterTheLastWords);

      expect(heard, <String>[
        'first hello',
        'first hello there (final)',
        'first done',
      ]);
    });

    const Map<String, SpeechFailure> codes = <String, SpeechFailure>{
      'error_no_match': SpeechFailure.nothingHeard,
      'error_speech_timeout': SpeechFailure.nothingHeard,
      'error_permission': SpeechFailure.permissionDenied,
      'error_language_unavailable': SpeechFailure.unavailable,
      'error_language_not_supported': SpeechFailure.unavailable,
      'error_busy': SpeechFailure.unavailable,
      'error_assets_not_installed': SpeechFailure.unavailable,
      'error_unknown (42)': SpeechFailure.unavailable,
    };
    for (final MapEntry<String, SpeechFailure> code in codes.entries) {
      testListen('maps ${code.key}, reported after the microphone closed, to '
          '${code.value.name}', (WidgetTester tester) async {
        await listen();
        phone.error(code.key);
        await tester.pump(_afterTheLastWords);

        expect(heard, <String>['first ${code.value.name}']);
      });
    }

    testListen('ends with onDone when the microphone closes without a reason', (
      WidgetTester tester,
    ) async {
      await listen();
      phone.close();
      expect(heard, isEmpty);

      await tester.pump(_afterTheLastWords);

      expect(heard, <String>['first done']);
    });

    testListen('may be started from the onDone of another', (
      WidgetTester tester,
    ) async {
      late Future<void> next;
      await listen(onDone: () => next = listen(name: 'second'));
      phone.words('one', isFinal: true);
      await next;
      phone.words('two', isFinal: true);

      expect(heard, <String>[
        'first one (final)',
        'second two (final)',
        'second done',
      ]);
    });
  });

  group('stop', () {
    testListen('closes the microphone and the final words still arrive', (
      WidgetTester tester,
    ) async {
      await listen();
      phone.words('hello');
      await recogniser.stop();
      expect(phone.calls.last, 'stop');
      expect(heard, <String>['first hello']);

      phone.words('hello there', isFinal: true);
      await tester.pump(_afterTheLastWords);

      expect(heard, <String>[
        'first hello',
        'first hello there (final)',
        'first done',
      ]);
    });

    testListen('keeps a word that nothing had been heard of yet', (_) async {
      await listen();
      await recogniser.stop();
      phone.words('yes', isFinal: true);

      expect(heard, <String>['first yes (final)', 'first done']);
    });

    testListen('makes the last words final when the phone sends no others', (
      WidgetTester tester,
    ) async {
      await listen();
      phone.words('hello');
      await recogniser.stop();
      await tester.pump(_afterTheLastWords);

      expect(heard, <String>[
        'first hello',
        'first hello (final)',
        'first done',
      ]);
    });

    testListen('ends with onDone after silence', (WidgetTester tester) async {
      await listen();
      await recogniser.stop();
      await tester.pump(_afterTheLastWords);

      expect(heard, <String>['first done']);
    });

    testListen('ends a listen that has not opened the microphone yet', (
      WidgetTester tester,
    ) async {
      phone.gate = Completer<void>();
      final Future<void> starting = listen();
      await tester.pump();
      expect(phone.calls, contains('initialize'));

      await recogniser.stop();
      phone.gate!.complete();
      await starting;

      expect(heard, <String>['first done']);
      expect(phone.listens, isEmpty);
    });

    testListen('does nothing without a listen', (_) async {
      await recogniser.stop();

      expect(phone.calls, isEmpty);
    });
  });

  group('cancel', () {
    testListen('lets nothing follow, not even what the phone reports late', (
      WidgetTester tester,
    ) async {
      await listen();
      phone.words('hello');
      await recogniser.cancel();
      phone
        ..words('hello there', isFinal: true)
        ..error('error_no_match');
      await tester.pump(_afterTheLastWords);

      expect(phone.calls.last, 'cancel');
      expect(heard, <String>['first hello']);
    });

    testListen('drops the last words of a stopped listen', (
      WidgetTester tester,
    ) async {
      await listen();
      await recogniser.stop();
      await recogniser.cancel();
      phone.words('hello', isFinal: true);
      await tester.pump(_afterTheLastWords);

      expect(heard, isEmpty);
    });

    testListen('before the permission is asked asks for none', (_) async {
      final Future<void> starting = listen();
      await recogniser.cancel();
      await starting;

      expect(phone.calls, isEmpty);
      expect(heard, isEmpty);
    });

    testListen('while the permission is asked opens no microphone', (
      WidgetTester tester,
    ) async {
      phone.gate = Completer<void>();
      final Future<void> starting = listen();
      await tester.pump();
      expect(phone.calls, contains('initialize'));

      await recogniser.cancel();
      phone.gate!.complete();
      await starting;

      expect(phone.listens, isEmpty);
      expect(heard, isEmpty);
    });

    testListen('while the microphone opens closes it again', (
      WidgetTester tester,
    ) async {
      await recogniser.prepare();
      phone.gate = Completer<void>();
      final Future<void> starting = listen();
      await tester.pump();
      expect(phone.calls.last, 'listen');

      await recogniser.cancel();
      phone.gate!.complete();
      await starting;
      phone.words('hello', isFinal: true);

      expect(phone.calls.last, 'cancel');
      expect(heard, isEmpty);
    });

    testListen('from the final onWords leaves out onDone', (
      WidgetTester tester,
    ) async {
      await listen(onWords: (_, _) => unawaited(recogniser.cancel()));
      phone.words('hello', isFinal: true);
      await tester.pump(_afterTheLastWords);

      expect(heard, isEmpty);
    });
  });

  group('a second listen', () {
    testListen('ends the first quietly, then starts', (
      WidgetTester tester,
    ) async {
      await listen();
      phone
        ..words('one')
        ..calls.clear();
      await listen(name: 'second', localeId: 'en_US');
      phone.words('two', isFinal: true);
      await tester.pump(_afterTheLastWords);

      expect(phone.calls.first, 'cancel');
      expect(phone.listens.last.localeId, 'en_US');
      expect(heard, <String>['first one', 'second two (final)', 'second done']);
    });

    testListen('waits for a stopped one, whose words never reach it', (
      WidgetTester tester,
    ) async {
      await listen();
      await recogniser.stop();
      final Future<void> second = listen(name: 'second');
      await tester.pump();
      expect(phone.listens, hasLength(1));

      phone.words('one', isFinal: true);
      await second;
      expect(phone.listens, hasLength(2));

      phone.words('two', isFinal: true);
      expect(heard, <String>['second two (final)', 'second done']);
    });

    testListen('replaces one that is still starting', (_) async {
      final Future<void> first = listen();
      final Future<void> second = listen(name: 'second');
      await first;
      await second;
      phone.words('two', isFinal: true);

      expect(phone.listens, hasLength(1));
      expect(heard, <String>['second two (final)', 'second done']);
    });
  });
}
