<p align="center">
  <img src="https://raw.githubusercontent.com/anilcancakir/magic_speech/master/.github/logo.png" width="120" alt="Magic Speech logo" />
</p>

<h1 align="center">Magic Speech</h1>

<p align="center">
  <strong>Dictate into a text field, with the audio staying on the phone.</strong><br/>
  The <code>Speech</code> facade turns speech into text with the recogniser of the Android or iOS device itself, refuses where the device cannot do it, and comes with a fake for tests.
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
| Install | `flutter pub add magic_speech`, then the two iOS usage strings |
| Import | `package:magic_speech/magic_speech.dart` |
| Entry points | `Speech` (facade), `SpeechPermission`, `SpeechFailure`, `FakeSpeech` (what `Speech.fake` returns) |
| Platforms | Android 12 and later, and iOS 15.0 and later. The package builds everywhere else and answers "not supported" there. Through `magic`, a Linux build needs `libsecret-1-dev` and a Windows build the C++ ATL component. |
| Requires | Dart >=3.13, Flutter >=3.47. The app does not have to be a Magic app: there is no provider to register and no Magic boot to wait for. |
| Dependencies | `magic` (the tvOS check), `dowel` (runs the installer). `magic` brings its own, such as `go_router`, `dio` and `flutter_secure_storage`, and their versions must fit the app's |
| License | MIT |

## Install

```bash
flutter pub add magic_speech
```

On iOS, say in `ios/Runner/Info.plist` why the app listens. iOS shows both texts when it asks, and ends an app that asks without them:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>The microphone hears what you dictate.</string>
<key>NSSpeechRecognitionUsageDescription</key>
<string>Your phone turns what you dictate into text.</string>
```

Android needs nothing: the `RECORD_AUDIO` permission and the recogniser query are in the package's own manifest, which Gradle merges into the app. In a Magic app, `dart run magic:dowel plugin:install magic_speech` prints these steps; there is no provider to register.

## Check the phone

Offer the microphone only where the phone recognises the language on its own.

```dart
import 'package:magic_speech/magic_speech.dart';

Future<bool> canDictate() => Speech.isSupported('en_US');
```

| Member | Returns | Meaning |
|--------|---------|---------|
| `Speech.isSupported(localeId)` | `Future<bool>` | Whether the device itself recognises the language. Asks for no permission. iOS answers for the language, Android 13 and later for the language and region; Android 12 answers for the phone as a whole. |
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
| `Speech.listen(...)` | Opens the microphone. It closes after `listenFor` (60 seconds) or a silence of `pauseFor` (4 seconds); the phone may close it sooner. |
| `Speech.stop()` | Closes the microphone. The final words and then `onDone` still arrive, within two and a half seconds. |
| `Speech.cancel()` | Closes the microphone and throws away what was heard. No callback follows. |

`onWords` gets everything heard so far each time. A listen ends exactly once, with `onDone` or with `onFailure`; a second `listen` cancels the first one without a callback. A silence and leaving the app keep the words so far as the final ones.

| `SpeechFailure` | When |
|-----------------|------|
| `nothingHeard` | The microphone closed by itself and the phone had recognised no words. |
| `permissionDenied` | The microphone or speech recognition is refused. The person can change it in the system settings. |
| `unavailable` | This phone cannot recognise the locale on the device, or a restriction rules speech recognition out. A retry does not help: hide the button. |
| `interrupted` | The listen could not start this time or broke off: a busy recogniser or microphone, a cancelled prompt, the app left before it opened. Offer a retry. |

## Privacy

The audio does not leave the phone, and each platform guarantees it in its own way:

- **iOS**: the microphone opens only when the recogniser that is about to listen reports `supportsOnDeviceRecognition`, and the request sets `requiresOnDeviceRecognition`, which forbids iOS to send the audio over the network.
- **Android**: the package only uses the recogniser of `SpeechRecognizer.createOnDeviceSpeechRecognizer`, which Android 12 and later provide for recognition on the device. The guarantee is that recogniser's own: it comes with the phone, and the package asks it to stay offline but cannot look inside it.

There is no network fallback to turn on, and the package logs no words, no audio and no locale.

## Test

`Speech.fake()` replaces the phone; the test plays the words.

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

## For AI coding agents

Rules for an agent writing code against this package. Each one is a mistake that costs a user a crash or a dead microphone button.

| Do | Because |
|----|---------|
| Import only `package:magic_speech/magic_speech.dart` | Everything under `src/` is private. |
| Hide the microphone button while `Speech.isSupported` is false | `listen` refuses there, and no other recogniser takes over. |
| Add both iOS usage strings before the first run | iOS ends an app that asks for the microphone or for speech recognition without them. |
| Replace the text on each `onWords`, do not append it | It carries everything heard so far, not only the new words. |
| Do not play a sound of the app during a listen on iOS | The listen takes the audio session: the sound stops and does not resume by itself. |
| Handle `unavailable` even after `isSupported` was true, and hide the button then | Android 12 answers for the phone, not for the language: a language that is not installed fails only in `listen`, as `interrupted` when the recogniser does not name the reason. |
| Keep the button on `interrupted` and offer a retry | The phone can dictate as far as it says; only this listen did not work. |
| Call `Speech.cancel()` when the screen is disposed | A listen otherwise keeps the microphone open and calls back into the closed screen. |
| Run one listen at a time | A second `Speech.listen` cancels the first without a callback, its last words included. |
| Do not wait for a callback after `Speech.cancel()` | None follows; reset the state where you cancel. |
| Do not fall back to another recogniser where this one refuses | It may send the audio to a server, which is what the refusal prevents. |

## Dependencies

`magic`, for `MagicPlatform.isTvOS`: Flutter reports an Apple TV as iOS, and the package answers "not supported" there. `dowel`, to run the installer through `dart run magic:dowel`. The microphone and the recogniser are the package's own code over the system frameworks.

## Links

- [Documentation](https://anilcancakir.com/magic/docs/speech/getting-started/installation): installation, `Speech` and testing
- [API reference](https://pub.dev/documentation/magic_speech/latest/)
- [llms.txt](llms.txt) and the [agent skill](skills/magic-speech/SKILL.md) for AI coding agents: `npx skills add anilcancakir/magic_speech`
- [Changelog](CHANGELOG.md)
- [Report an issue](https://github.com/anilcancakir/magic_speech/issues)
- [Security policy](SECURITY.md)

## License

MIT, see [LICENSE](LICENSE). Built by [Anılcan Çakır](https://anilcancakir.com).
