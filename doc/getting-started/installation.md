# Installation

Add `magic_speech` to a Flutter app, write the usage strings of iOS and macOS, add the macOS entitlement and check that the device recognises your language itself.

- [Install](#install)
- [Requirements](#requirements)
- [iOS](#ios)
- [macOS](#macos)
- [Android](#android)
- [Verify](#verify)
- [Related Documentation](#related-documentation)

<a name="install"></a>
## Install

```bash
flutter pub add magic_speech
```

```dart
import 'package:magic_speech/magic_speech.dart';
```

The barrel is the only import; everything under `src/` is private. `Speech` is a static facade: there is no provider to register and no config. In a Magic app you can also run the installer, which registers the package with dowel and prints the steps below:

```bash
dart run magic:dowel plugin:install magic_speech
```

<a name="requirements"></a>
## Requirements

| Requirement | Value |
|:------------|:------|
| Dart | `>=3.13.0` |
| Flutter | `>=3.47.0` |
| Xcode | 26 and later, to build for iOS |
| CocoaPods | Works for this package, but `magic` brings `app_settings`, which has no podspec from 8.0.0 on. An app that builds with a `Podfile` adds `app_settings: ^7.0.0` to its own dependencies. Swift Package Manager needs nothing |
| Android | 12 (API 31) and later to dictate, 13 (API 33) and later to wake on a phrase; an older version runs the app and answers "not supported" |
| iOS | 15.0 and later, on a device that recognises the locale itself |
| macOS | 12.0 and later, on a Mac that recognises the locale itself |
| Dependencies | `magic` (the tvOS check) and `dowel`, pulled in automatically. The app does not have to be a Magic app, but `magic` brings its own dependencies, such as `go_router`, `dio` and `flutter_secure_storage`, and their versions must fit the app's |
| Linux and Windows | Through `magic`, a Linux build needs `libsecret-1-dev` and a Windows build the C++ ATL component |

<a name="ios"></a>
## iOS

Say in `ios/Runner/Info.plist` why the app listens, in the app's own words:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>The microphone hears what you say.</string>
<key>NSSpeechRecognitionUsageDescription</key>
<string>Your device turns what you say into text.</string>
```

The system shows each one in its permission prompt, and ends an app that asks without them. The installer does not write them, because the words are the app's. An app in more than one language translates them in `InfoPlist.strings`.

<a name="macos"></a>
## macOS

Add the same two usage strings to `macos/Runner/Info.plist`:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>The microphone hears what you say.</string>
<key>NSSpeechRecognitionUsageDescription</key>
<string>Your Mac turns what you say into text.</string>
```

A sandboxed app, as `flutter create` makes it, also needs the audio input entitlement, in both `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`:

```xml
<key>com.apple.security.device.audio-input</key>
<true/>
```

<a name="android"></a>
## Android

Nothing to do. The package's own `AndroidManifest.xml` carries these entries, and Gradle merges them into the app:

| Entry | Why |
|:------|:----|
| `android.permission.RECORD_AUDIO` | The microphone. Android asks the person at the first `Speech.prepare`, `Speech.listen` or `Speech.wake`. |
| A query for `android.speech.RecognitionService` | Without it Android 11 and later hide the recogniser from the app. |
| `android.hardware.microphone`, not required | The permission alone would hide the app on Google Play from devices without a microphone. |

A language must be installed for the phone's on-device recogniser. The person does that in the system settings or in the system's own download dialog.

<a name="verify"></a>
## Verify

```dart
import 'package:flutter/widgets.dart';
import 'package:magic_speech/magic_speech.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  print(await Speech.isSupported('en_US'));
  print(await Speech.isWakeSupported('en_US'));
}
```

It prints `true` for the first where the device recognises American English itself, and for the second where it can also wait for a phrase in it. Neither asks for a permission.

<a name="related-documentation"></a>
## Related Documentation

- [Speech](../basics/speech.md): listening, the options and how a listen ends.
- [Wake Phrase](../basics/wake-phrase.md): hands-free talk after a phrase of your own.
- [Testing](../guides/testing.md): testing dictation and a wake without a device.
