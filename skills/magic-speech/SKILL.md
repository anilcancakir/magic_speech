---
name: magic-speech
description: "Dictate into a text field and wait for a wake phrase with on-device speech to text on Android, iOS and macOS through the Speech facade, and fake it in tests."
version: 1.0.0
when_to_use: "Use when code imports package:magic_speech, touches Speech or FakeSpeech, or an app needs dictation, a microphone button, push to talk or a wake phrase."
---

# magic_speech

On-device speech to text for a Flutter app on Android, iOS and macOS. The `Speech` facade asks the platform whether the device recognises a locale itself, asks for the permission, and either dictates (`Speech.listen`) or waits for the app's own phrase (`Speech.wake`). Where the device cannot do it, it refuses: the audio never goes to a server. `Speech.fake` replaces the device in a test.

This skill covers `magic_speech` only. It has no widget, no text to speech and no AI answer. The Magic framework is the `magic-framework` skill; this package takes only the tvOS check from `magic`, so the app needs no provider and no Magic boot.

## Install

```bash
flutter pub add magic_speech
```

Requires Dart >=3.13 and Flutter >=3.47. Import only the barrel, `package:magic_speech/magic_speech.dart`. There is no provider and no config.

1. iOS: add `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` to `ios/Runner/Info.plist`, in the app's own words. The system ends an app that asks without them.
2. macOS: add the same two to `macos/Runner/Info.plist`, and `com.apple.security.device.audio-input` to both `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`.
3. Leave the Android manifest alone. The package brings `RECORD_AUDIO`, the recogniser query and the optional microphone feature.

## Rules

1. Show the microphone button only while `Speech.isSupported(localeId)` is true, and offer a wake only while `Speech.isWakeSupported(localeId)` is. Neither asks for a permission. Both are false on the web, on tvOS and on every platform but Android, iOS and macOS. `isSupported` needs Android 12, a wake Android 13 with the language installed.
2. Tell the two failures of the device apart. `SpeechFailure.unavailable` means that this device cannot do it, so hide the button. `SpeechFailure.interrupted` means that this one listen or wake could not start or broke off (a busy recogniser or microphone, a cancelled prompt, the app left before it opened), so keep the button and offer a retry. Handle `unavailable` even after rule 1: iOS, macOS and Android 13 and later answer per language, but Android 12 answers for the phone as a whole, so a language that is not installed fails only in the listen. A recogniser that does not name the reason makes that `interrupted` on every try; when a retry fails the same way, say on Android that the language may be missing on the phone, and on iOS ask the person to turn on Dictation in Settings > General > Keyboard.
3. `Speech.listen` and `Speech.wake` call `Speech.prepare` themselves. Call `prepare` on your own only to explain the prompt first, and use `Speech.hasPermission`, which asks nothing, to know whether one is coming.
4. After `permissionDenied`, point to the system settings. iOS and macOS never ask again, and Android stops after a second refusal.
5. Replace the text on each `onWords`; it carries everything heard so far. Keep what was typed before the listen and write the words after it.
6. End your listening state in both `onDone` and `onFailure`. A listen calls exactly one of them, once. A silence without words is `nothingHeard`; `onDone` without words before it means that `Speech.stop` came first.
7. `Speech.stop` keeps the listen alive for its final words, up to two and a half seconds. `Speech.cancel` drops them, and no callback follows, so reset your state where you cancel.
8. Call `Speech.cancel()` in `dispose`, and `stop()` on every `WakeListen`. Otherwise the microphone stays open and the callbacks reach a disposed `State`.
9. A second `Speech.listen` cancels the first one without a callback, its last words included. Do not cancel by hand first.
10. Leaving the app ends a listen with the words so far; do not restart it when the person comes back. A wake pauses and resumes by itself.
11. For a button the person holds, pass `options: SpeechOptions(endOnSilence: false)`, `listen` on press and `stop` on release. On Android a recognition still ends on a silence of its own; the package starts the next one and joins the text, and what is said in the short gap is lost.
12. In a wake, show a light on `onWake` and act only on `onCommand`: `onWake` comes before the phrase is certain. A call cut off by a pause, a listen, leaving the app or a closed microphone gets neither `onCommand` nor `onDismiss`, so follow `WakeListen.state`.
13. Pause the wake while the app speaks its own answer, or it may hear itself. A wake listens only while the app is on screen: never promise more.
14. Choose a phrase with an opener and a name of two or more syllables. A phrase written as one word (`heynova`) is taken as it is; `WakeOptions.aliases` are for other spellings (`{'Hey Kalem': ['Hey Kelem']}`), and `WakeMatch.heard` shows while testing which ones the phone writes.
15. Do not fall back to another recogniser where this one refuses. It may send the audio to a server.
16. Play no sound of the app during a listen or a waiting wake on iOS: the microphone takes the audio session, and when it closes, a sound the app plays stops and does not resume.
17. Read `SpeechPermission.unavailable` as "nothing to ask the person for" (no recogniser, or a restriction) and `SpeechPermission.interrupted` as "ask again on the next tap" (Android cancelled the prompt or could not show it). Do not send the person to the app's settings for either.
18. State the privacy promise as it is: on iOS and macOS the system keeps the audio on the device, on Android the on-device recogniser that comes with the phone does. The package logs no words.

## Options

`Speech.defaults = SpeechOptions(...)` sets them for the app, `options:` (listen) or `speech:` (wake) for one call; a field left out takes the default, then the built-in value.

| `SpeechOptions` field | Built in | Honoured on |
|:----------------------|:---------|:------------|
| `listenFor`, `pauseFor`, `endOnSilence` | 60 s, 4 s, `true` | all, listens only |
| `hints` | none | iOS and macOS (at most 100), Android 13+ (best effort) |
| `punctuation` | `false` | iOS 16+, macOS 13+, Android 13+ (best effort) |
| `task` (`SpeechTask.dictation`, `search`, `confirmation`) | `dictation` | iOS, macOS |
| `maskOffensiveWords` | the device's own | Android 13+ (best effort) |
| `otherAudio` (`OtherAudio.pause`, `duck`, `mix`) | `pause` | iOS |
| `bluetooth`, `haptics` | `true`, `false` | iOS |

`WakeOptions`, on every platform with a wake: `silence` (700 ms), `commandWithin` (4 s), `commandFor` (20 s), `eager` (`true`), `strict` (`false`), `aliases` (none).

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

Wait for a phrase, and pause while answering:

```dart
import 'package:magic_speech/magic_speech.dart';

Future<WakeListen?> startWake(Future<void> Function(String command) answer) async {
  if (!await Speech.isWakeSupported('en_US')) return null;

  late final WakeListen wake;
  wake = await Speech.wake(
    phrases: <String>['Hey Nova'],
    localeId: 'en_US',
    onWake: (match) {},
    onCommand: (command) async {
      await wake.pause();
      try {
        await answer(command.words);
      } finally {
        await wake.resume();
      }
    },
    onFailure: (failure) => print(failure.name),
  );

  return wake;
}
```

## Testing

Call `final speech = Speech.fake();` and put the device back with `Speech.unfake()` in `tearDown`: the fake is a static that `Magic.flush()` does not clear, and `fake` leaves `Speech.defaults` alone. `Speech.fake(supported: false)` is a device that cannot dictate, `Speech.fake(wakeSupported: false)` one that cannot wake, `Speech.fake(granted: false)` a person who was not asked yet, `Speech.fake(permission: SpeechPermission.denied)` a refusal.

Play a listen with `speech.hear('hello')`, `speech.hear('hello there', isFinal: true)` (which also runs `onDone`), `speech.level(0.5)`, `speech.finish()` or `speech.fail(SpeechFailure.interrupted)`. `finish` closes the microphone as the device does: the last words become the final ones, then `onDone`; without words it is `nothingHeard`, or `onDone` after a `Speech.stop`. `fail` after a `Speech.stop` ends as `finish` does. Each throws a `StateError` when no listen is running. A fake listen has no timers: after `Speech.stop()` play the last words or call `finish`.

Play a wake with `speech.hearWake('Hey Nova lights off', isFinal: true)` in a `testWidgets` body; it runs the real timers, so move time with `tester.pump`, and end it with `await wake.stop()`.

Assert with `assertPrepared()`, `assertListened('en_US')`, `assertNothingListened()`, `assertWakeListened('Hey Nova')`, `assertStopped()` and `assertCancelled()`, or read `prepareCount`, `listenedLocales`, `listenedOptions`, `wakeRequests`, `stopCount`, `cancelCount` and `isListening`.
