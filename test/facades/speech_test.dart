import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';

import '../support/fake_speech_platform.dart';

void main() {
  testWidgets('the facade reaches the phone, with the default durations', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final FakeSpeechPlatform phone = FakeSpeechPlatform(
      tester.binding.defaultBinaryMessenger,
    );
    final List<String> heard = <String>[];
    final List<double> levels = <double>[];
    int opened = 0;

    Future<void> listen() {
      return Speech.listen(
        localeId: 'tr_TR',
        onWords: (String words, bool isFinal) => heard.add(words),
        onFailure: (SpeechFailure failure) => heard.add(failure.name),
        onDone: () => heard.add('done'),
        onOpen: () => opened++,
        onLevel: levels.add,
      );
    }

    try {
      // A fake that was put away leaves the phone behind the facade.
      Speech.fake(supported: false);
      Speech.unfake();

      expect(await Speech.isSupported('tr_TR'), isTrue);
      expect(await Speech.hasPermission(), isTrue);
      expect(await Speech.prepare(), SpeechPermission.granted);

      await listen();
      expect(phone.listens.single['listenFor'], 60000);
      expect(phone.listens.single['pauseFor'], 4000);
      expect(phone.listens.single['levels'], isTrue);
      expect(opened, 1);
      await phone.level(0.5);
      expect(levels, <double>[0.5]);

      await Speech.stop();
      await phone.words('hello', isFinal: true);
      expect(heard, <String>['hello', 'done']);

      await listen();
      await Speech.cancel();
      await phone.words('late', isFinal: true);
      expect(heard, <String>['hello', 'done']);

      // Words keep the pause away, so only the default listenFor can close it.
      await listen();
      for (int second = 0; second < 59; second++) {
        await phone.words('$second');
        await tester.pump(const Duration(seconds: 1));
      }
      expect(phone.calls.last.method, 'listen');
      await phone.words('last');
      await tester.pump(const Duration(seconds: 1));
      expect(phone.calls.last.method, 'stop');
      await Speech.cancel();

      expect(await Speech.isWakeSupported('tr_TR'), isTrue);
      final WakeListen wake = await Speech.wake(
        phrases: <String>['Hey Kalem'],
        localeId: 'tr_TR',
        onWake: (WakeMatch match) => heard.add('wake'),
        onWords: (String words) => heard.add('words'),
        onCommand: (WakeCommand command) => heard.add(command.words),
        onDismiss: () => heard.add('dismiss'),
        onLevel: levels.add,
        onFailure: (SpeechFailure failure) => heard.add(failure.name),
      );
      expect(phone.wakes.single['silence'], 700);
      expect(phone.wakes.single['levels'], isTrue);
      heard.clear();
      await phone.level(0.25, id: phone.lastWakeId);
      await phone.phrase('Hey Kalem sil', isFinal: true);
      await phone.phrase('Hey Kalem', round: 2);
      await phone.phrase('Tamam geliyorum her kalem', round: 2, closes: true);
      expect(levels, <double>[0.5, 0.25]);
      expect(heard, <String>['wake', 'words', 'sil', 'wake', 'dismiss']);
      await wake.stop();
    } finally {
      debugDefaultTargetPlatformOverride = null;
      phone.remove();
    }
  });

  for (final (String what, List<String> phrases, WakeOptions options)
      in <(String, List<String>, WakeOptions)>[
        ('no phrase', <String>[], const WakeOptions()),
        ('an empty phrase', <String>['Hey Kalem', ' '], const WakeOptions()),
        ('a phrase of signs', <String>['?!'], const WakeOptions()),
        (
          'an alias of signs',
          <String>['Hey Kalem'],
          const WakeOptions(
            aliases: <String, List<String>>{
              'Hey Kalem': <String>['...'],
            },
          ),
        ),
      ]) {
    test('a wake for $what is an ArgumentError', () {
      final FakeSpeech fake = Speech.fake();
      addTearDown(Speech.unfake);

      expect(
        () => Speech.wake(
          phrases: phrases,
          localeId: 'tr_TR',
          options: options,
          onWake: (_) {},
          onCommand: (_) {},
          onFailure: (_) {},
        ),
        throwsArgumentError,
      );
      expect(fake.wakeRequests, isEmpty);
    });
  }
}
