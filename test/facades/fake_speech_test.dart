import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';

void main() {
  late List<String> heard;

  Future<void> listen({
    String name = 'first',
    String localeId = 'tr_TR',
    void Function(String words, bool isFinal)? onWords,
    void Function()? onDone,
    void Function()? onOpen,
    void Function(double level)? onLevel,
    SpeechOptions? options,
  }) {
    return Speech.listen(
      localeId: localeId,
      onOpen: onOpen,
      onLevel: onLevel,
      options: options,
      onWords:
          onWords ??
          (String words, bool isFinal) =>
              heard.add('$name $words${isFinal ? ' (final)' : ''}'),
      onFailure: (SpeechFailure failure) => heard.add('$name ${failure.name}'),
      onDone: onDone ?? () => heard.add('$name done'),
    );
  }

  setUp(() => heard = <String>[]);

  tearDown(() {
    Speech.unfake();
    Speech.defaults = const SpeechOptions();
  });

  test('records the resolved options of every listen, oldest first', () async {
    final FakeSpeech fake = Speech.fake(supported: false);
    Speech.defaults = const SpeechOptions(punctuation: true);

    await listen();
    fake.supported = true;
    await listen(options: const SpeechOptions(hints: <String>['magic']));

    expect(fake.listenedOptions, <SpeechOptions>[
      SpeechOptions.builtIn.copyWith(punctuation: true),
      SpeechOptions.builtIn.copyWith(
        punctuation: true,
        hints: <String>['magic'],
      ),
    ]);
  });

  test('onOpen runs when a listen starts', () async {
    final FakeSpeech fake = Speech.fake();

    await listen(onOpen: () => heard.add('open'));
    fake.hear('hello');

    expect(heard, <String>['open', 'first hello']);
  });

  test('onOpen does not run for a refused listen', () async {
    Speech.fake(permission: SpeechPermission.denied);

    await listen(onOpen: () => heard.add('open'));

    expect(heard, <String>['first permissionDenied']);
  });

  test('level plays a level until the listen ends', () async {
    final FakeSpeech fake = Speech.fake();
    expect(() => fake.level(0.5), throwsStateError);

    await listen(onLevel: (double level) => heard.add('level $level'));
    fake.level(0.25);
    await Speech.stop();
    fake.level(0.5);
    fake.finish();

    expect(heard, <String>['level 0.25', 'level 0.5', 'first done']);
    expect(() => fake.level(0.75), throwsStateError);
  });

  test('level without an onLevel is nothing', () async {
    final FakeSpeech fake = Speech.fake();
    await listen();

    fake.level(1);

    expect(heard, isEmpty);
    expect(fake.isListening, isTrue);
  });

  test('answers support, permission and prepare as told', () async {
    final FakeSpeech fake = Speech.fake();

    expect(await Speech.isSupported('tr_TR'), isTrue);
    expect(await Speech.hasPermission(), isTrue);
    expect(await Speech.prepare(), SpeechPermission.granted);

    fake.supported = false;
    expect(await Speech.isSupported('tr_TR'), isFalse);
  });

  test('a permission not asked yet is granted by prepare', () async {
    Speech.fake(granted: false);

    expect(await Speech.hasPermission(), isFalse);
    expect(await Speech.prepare(), SpeechPermission.granted);
    expect(await Speech.hasPermission(), isTrue);
  });

  test('a refused permission stays refused and ends a listen', () async {
    Speech.fake(permission: SpeechPermission.denied);

    expect(await Speech.prepare(), SpeechPermission.denied);
    expect(await Speech.hasPermission(), isFalse);

    await listen();
    expect(heard, <String>['first permissionDenied']);
  });

  for (final (SpeechPermission permission, SpeechFailure failure)
      in <(SpeechPermission, SpeechFailure)>[
        (SpeechPermission.unavailable, SpeechFailure.unavailable),
        (SpeechPermission.interrupted, SpeechFailure.interrupted),
      ]) {
    test('a listen fails with ${failure.name} when prepare does', () async {
      final FakeSpeech fake = Speech.fake(permission: permission);

      await listen();

      expect(heard, <String>['first ${failure.name}']);
      expect(fake.isListening, isFalse);
    });
  }

  test('hear plays words, and the final ones end the listen', () async {
    final FakeSpeech fake = Speech.fake();
    await listen();
    expect(fake.isListening, isTrue);

    fake.hear('hello');
    fake.hear('hello there', isFinal: true);

    expect(heard, <String>[
      'first hello',
      'first hello there (final)',
      'first done',
    ]);
    expect(fake.isListening, isFalse);
  });

  test('fail ends the listen', () async {
    final FakeSpeech fake = Speech.fake();

    await listen();
    fake.fail(SpeechFailure.permissionDenied);

    expect(heard, <String>['first permissionDenied']);
    expect(fake.isListening, isFalse);
  });

  group('finish, as on the phone,', () {
    test('makes the words so far final', () async {
      final FakeSpeech fake = Speech.fake();
      await listen();
      fake.hear('hello');
      fake.finish();

      expect(heard, <String>[
        'first hello',
        'first hello (final)',
        'first done',
      ]);
      expect(fake.isListening, isFalse);
    });

    test('fails with nothingHeard without a word', () async {
      final FakeSpeech fake = Speech.fake();
      await listen();
      fake.finish();

      expect(heard, <String>['first nothingHeard']);
      expect(fake.isListening, isFalse);
    });

    test('is no failure without a word after a stop', () async {
      final FakeSpeech fake = Speech.fake();
      await listen();
      await Speech.stop();
      fake.finish();

      expect(heard, <String>['first done']);
    });

    test('leaves out onDone after a cancel from the final words', () async {
      final FakeSpeech fake = Speech.fake();
      await listen(
        onWords: (_, bool isFinal) {
          if (isFinal) Speech.cancel();
        },
      );
      fake.hear('hello');
      fake.finish();

      expect(heard, isEmpty);
    });
  });

  test(
    'hear reports only new words and keeps them past an empty end',
    () async {
      final FakeSpeech fake = Speech.fake();
      await listen();
      fake.hear('hello');
      fake.hear('hello');
      fake.hear('');
      fake.hear('', isFinal: true);

      expect(heard, <String>[
        'first hello',
        'first hello (final)',
        'first done',
      ]);
    },
  );

  test('a listen ends even when the app throws on the final words', () async {
    final FakeSpeech fake = Speech.fake();
    await listen(onWords: (_, _) => throw StateError('in the app'));

    expect(() => fake.hear('hello', isFinal: true), throwsStateError);

    expect(heard, <String>['first done']);
    expect(fake.isListening, isFalse);
  });

  test('stop leaves the listen open for its last words', () async {
    final FakeSpeech fake = Speech.fake();
    await listen();
    await Speech.stop();
    expect(heard, isEmpty);

    fake.hear('hello', isFinal: true);

    expect(heard, <String>['first hello (final)', 'first done']);
  });

  test('a failure after a stop keeps the words, as on the phone', () async {
    final FakeSpeech fake = Speech.fake();
    await listen();
    fake.hear('hello');
    await Speech.stop();
    fake.fail(SpeechFailure.interrupted);

    expect(heard, <String>['first hello', 'first hello (final)', 'first done']);
  });

  test('cancel ends the listen without a callback', () async {
    final FakeSpeech fake = Speech.fake();
    await listen();
    await Speech.cancel();

    expect(fake.isListening, isFalse);
    expect(heard, isEmpty);
    expect(() => fake.hear('late'), throwsStateError);
    expect(() => fake.fail(SpeechFailure.unavailable), throwsStateError);
    expect(fake.finish, throwsStateError);
  });

  test('a second listen ends the first quietly', () async {
    final FakeSpeech fake = Speech.fake();
    await listen();
    await listen(name: 'second');

    fake.hear('hello', isFinal: true);

    expect(heard, <String>['second hello (final)', 'second done']);
  });

  test('an unsupported locale fails with unavailable', () async {
    final FakeSpeech fake = Speech.fake(supported: false);
    await listen();

    expect(heard, <String>['first unavailable']);
    expect(fake.isListening, isFalse);
  });

  test('a listen may be started from the onDone of another', () async {
    final FakeSpeech fake = Speech.fake();
    await listen(onDone: () => listen(name: 'second'));
    fake.hear('one', isFinal: true);
    expect(fake.isListening, isTrue);

    fake.hear('two', isFinal: true);

    expect(heard, <String>[
      'first one (final)',
      'second two (final)',
      'second done',
    ]);
  });

  group('assertions', () {
    final Matcher fails = throwsA(isA<AssertionError>());

    test('assertPrepared', () async {
      final FakeSpeech fake = Speech.fake();
      expect(fake.assertPrepared, fails);

      await Speech.prepare();

      fake.assertPrepared();
      expect(fake.prepareCount, 1);
    });

    test('assertListened and assertNothingListened', () async {
      final FakeSpeech fake = Speech.fake();
      fake.assertNothingListened();
      expect(() => fake.assertListened('tr_TR'), fails);

      await listen();

      fake.assertListened('tr_TR');
      expect(() => fake.assertListened('en_US'), fails);
      expect(fake.assertNothingListened, fails);
      expect(fake.listenedLocales, <String>['tr_TR']);
    });

    test('assertStopped and assertCancelled', () async {
      final FakeSpeech fake = Speech.fake();
      expect(fake.assertStopped, fails);
      expect(fake.assertCancelled, fails);

      await listen();
      await Speech.stop();
      fake.assertStopped();
      expect(fake.stopCount, 1);

      await Speech.cancel();
      fake.assertCancelled();
      expect(fake.cancelCount, 1);
    });
  });
}
