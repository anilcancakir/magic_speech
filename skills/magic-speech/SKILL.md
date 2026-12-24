---
name: magic-speech
description: "Dictate into a text field with on-device speech to text on Android and iOS through the Speech facade, and fake it in tests."
version: 1.0.0
when_to_use: "Use when code imports package:magic_speech, touches Speech or FakeSpeech, or an app needs dictation or a microphone button."
---

# magic_speech

On-device speech to text for a Flutter app on Android and iOS. The `Speech` facade asks the platform whether the phone recognises a locale itself, asks for the permission, opens the microphone and hands over the words. Where the device cannot do it, `Speech.listen` refuses: the audio never goes to a server. `Speech.fake` replaces the phone in a test.

This skill covers `magic_speech` only. It has no widget and no text to speech. The Magic framework is the `magic-framework` skill; this package takes only the tvOS check from `magic`, so the app needs no provider and no Magic boot.

## Install

```bash
flutter pub add magic_speech
```

Requires Dart >=3.13 and Flutter >=3.47. Import only the barrel, `package:magic_speech/magic_speech.dart`. There is no provider and no config.

1. Add `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` to `ios/Runner/Info.plist`, in the app's own words. iOS ends an app that asks without them.
2. Leave the Android manifest alone. The package brings `RECORD_AUDIO`, the recogniser query and the optional microphone feature.

## Rules

1. Show the microphone button only while `Speech.isSupported(localeId)` is true. It asks for no permission. It is false below Android 12, on the web, on tvOS and on every platform but Android and iOS.
2. Tell the two failures of the phone apart. `SpeechFailure.unavailable` means that this phone cannot do it, so hide the button. `SpeechFailure.interrupted` means that this one listen could not start or broke off (a busy recogniser or microphone, a cancelled prompt, the app left before it opened), so keep the button and offer a retry. Handle `unavailable` even after rule 1: iOS and Android 13 and later answer per language, but Android 12 answers for the phone as a whole, so a language that is not installed fails only in the listen. A recogniser that does not name the reason makes that `interrupted` on every try; when a retry fails the same way, say on Android that the language may be missing on the phone, and on iOS ask the person to turn on Dictation in Settings > General > Keyboard.
3. `Speech.listen` calls `Speech.prepare` itself. Call `prepare` on your own only to explain the prompt first, and use `Speech.hasPermission`, which asks nothing, to know whether one is coming.
4. After `permissionDenied`, point to the system settings. iOS never asks again, and Android stops after a second refusal.
5. Replace the text on each `onWords`; it carries everything heard so far. Keep what was typed before the listen and write the words after it.
6. End your listening state in both `onDone` and `onFailure`. A listen calls exactly one of them, once. A silence without words is `nothingHeard`; `onDone` without words before it means that `Speech.stop` came first.
7. `Speech.stop` keeps the listen alive for its final words, up to two and a half seconds. `Speech.cancel` drops them, and no callback follows, so reset your state where you cancel.
8. Call `Speech.cancel()` in `dispose`. Otherwise the microphone stays open and the callbacks reach a disposed `State`.
9. A second `Speech.listen` cancels the first one without a callback, its last words included. Do not cancel by hand first.
10. Leaving the app ends a listen with the words so far. Do not restart it on your own when the person comes back.
11. Do not fall back to another recogniser where this one refuses. It may send the audio to a server.
12. Play no sound of the app during a listen on iOS. The listen takes the audio session, so the sound stops and does not resume by itself; start it again in `onDone` or `onFailure`.
13. Read `SpeechPermission.unavailable` as "nothing to ask the person for" (no recogniser, or an iOS restriction) and `SpeechPermission.interrupted` as "ask again on the next tap" (Android cancelled the prompt or could not show it). Do not send the person to the app's settings for either.
14. State the privacy promise as it is: on iOS the system keeps the audio on the phone, on Android the on-device recogniser that comes with the phone does. The package logs no words.

`listenFor` (default 60 seconds) is the longest the microphone stays open, and `pauseFor` (default 4 seconds) the silence that closes it, the silence before the first word included. The phone may close it sooner.

## Recipes

Write dictated words after what was typed:

```dart
import 'package:flutter/widgets.dart';
import 'package:magic_speech/magic_speech.dart';

Future<void> dictateInto(
  TextEditingController field, {
  required void Function(SpeechFailure? failure) onEnd,
}) {
  final String typed = field.text;

  return Speech.listen(
    localeId: 'en_US',
    onWords: (words, isFinal) => field.text = '$typed $words'.trim(),
    onFailure: onEnd,
    onDone: () => onEnd(null),
  );
}
```

Explain the permission before the system asks:

```dart
import 'package:magic_speech/magic_speech.dart';

Future<bool> readyToDictate(Future<void> Function() explain) async {
  if (!await Speech.hasPermission()) await explain();

  return await Speech.prepare() == SpeechPermission.granted;
}
```

## Testing

Call `final speech = Speech.fake();` and put the phone back with `Speech.unfake()` in `tearDown`: the fake is a static that `Magic.flush()` does not clear. `Speech.fake(supported: false)` is a phone that cannot dictate, `Speech.fake(granted: false)` a person who was not asked yet, `Speech.fake(permission: SpeechPermission.denied)` a refusal.

Play a listen with `speech.hear('hello')`, `speech.hear('hello there', isFinal: true)` (which also runs `onDone`), `speech.finish()` or `speech.fail(SpeechFailure.interrupted)`. `finish` closes the microphone as the phone does: the last words become the final ones, then `onDone`; without words it is `nothingHeard`, or `onDone` after a `Speech.stop`. `fail` after a `Speech.stop` ends as `finish` does. Each throws a `StateError` when no listen is running. The fake has no timers: after `Speech.stop()` play the last words or call `finish`.

Assert with `assertPrepared()`, `assertListened('en_US')`, `assertNothingListened()`, `assertStopped()` and `assertCancelled()`, or read `prepareCount`, `listenedLocales`, `stopCount`, `cancelCount` and `isListening`.
