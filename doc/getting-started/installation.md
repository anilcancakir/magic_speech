# Installation

Add `magic_speech` to a Flutter app, write the two iOS usage strings and check that the phone recognises your language on the device.

- [Install](#install)
- [Requirements](#requirements)
- [iOS](#ios)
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

The barrel is the only import; everything under `src/` is private. `Speech` is a static facade: there is no provider to register and no config. In a Magic app you can also run the installer, which registers the package with dowel and prints the iOS step below:

```bash
dart run magic:dowel plugin:install magic_speech
```

<a name="requirements"></a>
## Requirements

| Requirement | Value |
|:------------|:------|
| Dart | `>=3.13.0` |
| Flutter | `>=3.47.0` |
| Android | 12 (API 31) and later to dictate; an older version runs the app and answers "not supported" |
| iOS | 15.0 and later, on a phone that recognises the locale on the device |
| Dependencies | `magic` (the tvOS check) and `dowel`, pulled in automatically. The app does not have to be a Magic app, but `magic` brings its own dependencies, such as `go_router`, `dio` and `flutter_secure_storage`, and their versions must fit the app's |
| Linux and Windows | Through `magic`, a Linux build needs `libsecret-1-dev` and a Windows build the C++ ATL component |

<a name="ios"></a>
## iOS

Say in `ios/Runner/Info.plist` why the app listens, in the app's own words:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>The microphone hears what you dictate.</string>
<key>NSSpeechRecognitionUsageDescription</key>
<string>Your phone turns what you dictate into text.</string>
```

iOS shows each one in its permission prompt, and ends an app that asks without them. The installer does not write them, because the words are the app's. An app in more than one language translates them in `InfoPlist.strings`.

<a name="android"></a>
## Android

Nothing to do. The package's own `AndroidManifest.xml` carries these entries, and Gradle merges them into the app:

| Entry | Why |
|:------|:----|
| `android.permission.RECORD_AUDIO` | The microphone. Android asks the person at the first `Speech.prepare` or `Speech.listen`. |
| A query for `android.speech.RecognitionService` | Without it Android 11 and later hide the recogniser from the app. |
| `android.hardware.microphone`, not required | The permission alone would hide the app on Google Play from devices without a microphone. |

<a name="verify"></a>
## Verify

```dart
import 'package:flutter/widgets.dart';
import 'package:magic_speech/magic_speech.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  print(await Speech.isSupported('en_US'));
}
```

It prints `true` on a phone that recognises American English itself, and asks for no permission.

<a name="related-documentation"></a>
## Related Documentation

- [Speech](../basics/speech.md): listening, and how a listen ends.
- [Testing](../guides/testing.md): testing dictation without a phone.
