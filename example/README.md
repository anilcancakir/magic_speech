# magic_speech example

Two sections. `Dictate` runs `Speech.listen` and shows the words as the device hears them; tapping it again runs `Speech.stop`. `Start waiting` runs `Speech.wake` for "Hey Nova" and shows the state, the words so far and the last command. Where the device cannot recognise English itself, the screen says so instead.

```bash
cd example
flutter create --platforms=android,ios,macos .
flutter run
```

`flutter create` adds the platform folders once; it leaves `lib/` and `pubspec.yaml` as they are. Before the first run on iOS or macOS, add `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` to `ios/Runner/Info.plist` and `macos/Runner/Info.plist`, or the system ends the app when it asks for the permission. On macOS, also add the `com.apple.security.device.audio-input` entitlement to `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`.
