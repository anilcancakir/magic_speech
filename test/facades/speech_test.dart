import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';
import 'package:speech_to_text_platform_interface/speech_to_text_platform_interface.dart';

import '../support/fake_speech_platform.dart';

void main() {
  testWidgets('the facade reaches the phone, with the default durations', (
    WidgetTester tester,
  ) async {
    const MethodChannel onDevice = MethodChannel('magic_speech/on_device');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      onDevice,
      (_) async => true,
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final FakeSpeechPlatform phone = FakeSpeechPlatform();
    SpeechToTextPlatform.instance = phone;
    final List<String> heard = <String>[];

    Future<void> listen() {
      return Speech.listen(
        localeId: 'tr_TR',
        onWords: (String words, bool isFinal) => heard.add(words),
        onFailure: (SpeechFailure failure) => heard.add(failure.name),
        onDone: () => heard.add('done'),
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
      expect(phone.listens.single.listenFor, const Duration(seconds: 60));
      expect(phone.listens.single.pauseFor, const Duration(seconds: 4));

      await Speech.stop();
      phone.words('hello', isFinal: true);
      expect(heard, <String>['hello', 'done']);

      await listen();
      await Speech.cancel();
      phone.words('late', isFinal: true);
      expect(heard, <String>['hello', 'done']);

      await tester.pump(const Duration(minutes: 2));
    } finally {
      debugDefaultTargetPlatformOverride = null;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        onDevice,
        null,
      );
    }
  });
}
