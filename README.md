<p align="center">
  <img src="https://raw.githubusercontent.com/anilcancakir/magic_speech/master/.github/logo.png" width="120" alt="Magic Speech logo" />
</p>

<h1 align="center">Magic Speech</h1>

<p align="center">
  <strong>Dictate into a text field, or talk hands-free after your app's own phrase, with the audio staying on the device.</strong><br/>
  The <code>Speech</code> facade turns speech into text with the recogniser of the Android, iOS or macOS device itself, refuses where the device cannot do it, and comes with a fake for tests.
</p>

<p align="center">
  <a href="https://pub.dev/packages/magic_speech"><img src="https://img.shields.io/pub/v/magic_speech.svg" alt="pub package"></a>
  <a href="https://github.com/anilcancakir/magic_speech/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/anilcancakir/magic_speech/ci.yml?branch=master&label=CI" alt="CI"></a>
  <a href="https://codecov.io/gh/anilcancakir/magic_speech"><img src="https://codecov.io/gh/anilcancakir/magic_speech/graph/badge.svg" alt="codecov"></a>
  <a href="https://opensource.org/licenses/MIT"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT"></a>
  <a href="https://pub.dev/packages/magic_speech/score"><img src="https://img.shields.io/pub/points/magic_speech" alt="pub points"></a>
</p>

<p align="center">
  <a href="https://anilcancakir.com/magic/docs/speech">Documentation</a> ·
  <a href="https://pub.dev/packages/magic_speech">pub.dev</a> ·
  <a href="https://github.com/anilcancakir/magic_speech/issues">Issues</a>
</p>

## At a glance

| Fact | Value |
|---|---|
| Package | [`magic_speech`](https://pub.dev/packages/magic_speech) |
| Install | `flutter pub add magic_speech`, then the usage strings on iOS and macOS |
| Import | `package:magic_speech/magic_speech.dart` |
| Entry points | `Speech` (facade), `SpeechOptions`, `WakeOptions`, `WakeListen`, `SpeechPermission`, `SpeechFailure`, `FakeSpeech` (what `Speech.fake` returns) |
| Platforms | Android 12 and later (wake phrase: 13 and later), iOS 15.0 and later, macOS 12.0 and later. The package builds everywhere else and answers "not supported" there. Through `magic`, a Linux build needs `libsecret-1-dev` and a Windows build the C++ ATL component. |
| Requires | Dart >=3.13, Flutter >=3.47. The app does not have to be a Magic app: there is no provider to register and no Magic boot to wait for. |
| Dependencies | `magic` (the tvOS check), `dowel` (runs the installer). `magic` brings its own, such as `go_router`, `dio` and `flutter_secure_storage`, and their versions must fit the app's |
| License | MIT |

## Install

```bash
flutter pub add magic_speech
```

On iOS and macOS, say in `ios/Runner/Info.plist` and `macos/Runner/Info.plist` why the app listens. The system shows both texts when it asks, and ends an app that asks without them:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>The microphone hears what you say.</string>
<key>NSSpeechRecognitionUsageDescription</key>
<string>Your device turns what you say into text.</string>
```

A sandboxed macOS app also needs the audio input entitlement, in both `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`:

```xml
<key>com.apple.security.device.audio-input</key>
<true/>
```

Android needs nothing: the `RECORD_AUDIO` permission and the recogniser query are in the package's own manifest, which Gradle merges into the app. In a Magic app, `dart run magic:dowel plugin:install magic_speech` prints these steps; there is no provider to register.

## Check the device

Offer the microphone only where the device recognises the language on its own.

```dart
import 'package:magic_speech/magic_speech.dart';

Future<bool> canDictate() => Speech.isSupported('en_US');
```

| Member | Returns | Meaning |
|--------|---------|---------|
| `Speech.isSupported(localeId)` | `Future<bool>` | Whether the device itself recognises the language. Asks for no permission. iOS and macOS answer for the language, Android 13 and later for the language and region; Android 12 answers for the phone as a whole. |
| `Speech.isWakeSupported(localeId)` | `Future<bool>` | The same for a wake phrase. Android needs version 13 and the language installed. |
| `Speech.hasPermission()` | `Future<bool>` | Whether the permission is there already. Asks nothing. |
| `Speech.prepare()` | `Future<SpeechPermission>` | `granted`, `denied`, `unavailable` or `interrupted`. Asks the first time. |

## Listen

```dart
import 'package:flutter/widgets.dart';
import 'package:magic_speech/magic_speech.dart';

Future<void> dictate(TextEditingController field) {
  return Speech.listen(
    localeId: 'en_US',
    onWords: (String words, bool isFinal) => field.text = words,
    onFailure: (SpeechFailure failure) => print(failure.name),
    onDone: () => print('The microphone is closed.'),
  );
}
```

| Member | Meaning |
|--------|---------|
| `Speech.listen(...)` | Opens the microphone. It closes after `listenFor` (60 seconds) or a silence of `pauseFor` (4 seconds); the device may close it sooner. `onOpen` and `onLevel` are optional. |
| `Speech.stop()` | Closes the microphone. The final words and then `onDone` still arrive, within two and a half seconds. |
| `Speech.cancel()` | Closes the microphone and throws away what was heard. No callback follows. |
| `Speech.defaults` | The `SpeechOptions` every listen and wake starts from; `options` of one call wins. |

`onWords` gets everything heard so far each time. A listen ends exactly once, with `onDone` or with `onFailure`; a second `listen` cancels the first one without a callback. A silence and leaving the app keep the words so far as the final ones. For a button the person holds, pass `options: const SpeechOptions(endOnSilence: false)`, call `listen` on press and `stop` on release.

`SpeechOptions` also sets `hints`, `punctuation`, `task`, `maskOffensiveWords`, `otherAudio`, `bluetooth` and `haptics`. Which platform honours which is in [Options](https://anilcancakir.com/magic/docs/speech/basics/speech#options).

| `SpeechFailure` | When |
|-----------------|------|
| `nothingHeard` | The microphone closed by itself and the phone had recognised no words. |
| `permissionDenied` | The microphone or speech recognition is refused. The person can change it in the system settings. |
| `unavailable` | This device cannot recognise the locale itself, or a restriction rules speech recognition out. A retry does not help: hide the button. |
| `interrupted` | The listen could not start this time or broke off: a busy recogniser or microphone, a cancelled prompt, the app left before it opened. Offer a retry. |

## Wake phrase

While the app is on screen, `Speech.wake` waits for a phrase of your own and hands over what is said after it.

```dart
import 'package:magic_speech/magic_speech.dart';

Future<WakeListen> startWake(void Function(String command) ask) {
  return Speech.wake(
    phrases: <String>['Hey Nova'],
    localeId: 'en_US',
    onWake: (match) => print('Heard ${match.phrase}.'),
    onCommand: (command) => ask(command.words),
    onDismiss: () => print('It was not the phrase.'),
    onFailure: (failure) => print(failure.name),
  );
}
```

`onWake` comes at once, before the phrase is certain, so show a light there and act only on `onCommand`. The returned `WakeListen` has `pause`, `resume`, `stop` and a `state`; pause it while the app speaks an answer, or it may hear itself. It does not listen in the background, behind the lock screen or with the app closed. The [wake phrase page](https://anilcancakir.com/magic/docs/speech/basics/wake-phrase) covers phrases, options and states.

## Privacy

The audio does not leave the device, and each platform guarantees it in its own way:

- **iOS and macOS**: the microphone opens only when the recogniser that is about to listen reports `supportsOnDeviceRecognition`, and the request sets `requiresOnDeviceRecognition`, which forbids the system to send the audio over the network.
- **Android**: the package only uses the recogniser of `SpeechRecognizer.createOnDeviceSpeechRecognizer`, which Android 12 and later provide for recognition on the device. The guarantee is that recogniser's own: it comes with the phone, and the package asks it to stay offline but cannot look inside it.

There is no network fallback to turn on, and the package logs no words, no audio and no locale. While a wake waits the microphone stays open, iOS and Android show their microphone indicator, and only the texts of the open phrase reach Dart: the app hears of nothing but the phrase and its command.

## Test

`Speech.fake()` replaces the device; the test plays the words.

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';

void main() {
  tearDown(Speech.unfake);

  test('the words land in the note', () async {
    final FakeSpeech speech = Speech.fake();
    String note = '';

    await Speech.listen(
      localeId: 'en_US',
      onWords: (String words, bool isFinal) => note = words,
      onFailure: (_) {},
      onDone: () {},
    );
    speech.hear('hello', isFinal: true);

    expect(note, 'hello');
    speech.assertListened('en_US');
  });
}
```

A wake is played with `hearWake` in a `testWidgets` body; see the [testing guide](https://anilcancakir.com/magic/docs/speech/guides/testing).

## For AI coding agents

Rules for an agent writing code against this package. Each one is a mistake that costs a user a crash or a dead microphone button.

| Do | Because |
|----|---------|
| Import only `package:magic_speech/magic_speech.dart` | Everything under `src/` is private. |
| Hide the microphone button while `Speech.isSupported` is false, and the wake while `Speech.isWakeSupported` is | `listen` and `wake` refuse there, and no other recogniser takes over. |
| Add both usage strings on iOS and macOS before the first run, and the audio input entitlement on macOS | The system ends an app that asks for the microphone or for speech recognition without the strings, and the sandbox keeps the microphone from an app without the entitlement. |
| Replace the text on each `onWords`, do not append it | It carries everything heard so far, not only the new words. |
| Do not play a sound of the app during a listen on iOS | The listen takes the audio session: the sound stops and does not resume by itself. |
| Handle `unavailable` even after `isSupported` was true, and hide the button then | Android 12 answers for the phone, not for the language: a language that is not installed fails only in `listen`, as `interrupted` when the recogniser does not name the reason. |
| Keep the button on `interrupted` and offer a retry | The device can dictate as far as it says; only this listen did not work. |
| Call `Speech.cancel()` when the screen is disposed, and `stop` on a `WakeListen` | The microphone otherwise stays open and calls back into the closed screen. |
| Run one listen at a time | A second `Speech.listen` cancels the first without a callback, its last words included. |
| Do not wait for a callback after `Speech.cancel()` | None follows; reset the state where you cancel. |
| Act on `onCommand`, never on `onWake`, and follow `state` | `onWake` comes before the phrase is certain, and a call that is cut off gets neither `onCommand` nor `onDismiss`. |
| Pause the wake while the app speaks its answer | It may hear itself. |
| Do not fall back to another recogniser where this one refuses | It may send the audio to a server, which is what the refusal prevents. |

## Dependencies

`magic`, for `MagicPlatform.isTvOS`: Flutter reports an Apple TV as iOS, and the package answers "not supported" there. `dowel`, to run the installer through `dart run magic:dowel`. The microphone and the recogniser are the package's own code over the system frameworks.

## Links

- [Documentation](https://anilcancakir.com/magic/docs/speech/getting-started/installation): installation, `Speech`, the wake phrase and testing
- [API reference](https://pub.dev/documentation/magic_speech/latest/)
- [llms.txt](llms.txt) and the [agent skill](skills/magic-speech/SKILL.md) for AI coding agents: `npx skills add anilcancakir/magic_speech`
- [Changelog](CHANGELOG.md)
- [Report an issue](https://github.com/anilcancakir/magic_speech/issues)
- [Security policy](SECURITY.md)

## License

MIT, see [LICENSE](LICENSE). Built by [Anılcan Çakır](https://anilcancakir.com).
