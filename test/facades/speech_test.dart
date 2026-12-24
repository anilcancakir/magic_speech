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
    } finally {
      debugDefaultTargetPlatformOverride = null;
      phone.remove();
    }
  });
}
