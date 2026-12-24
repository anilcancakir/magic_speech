# magic_speech example

One button. `Dictate` runs `Speech.listen` and shows the words as the phone hears them; tapping it again runs `Speech.stop`. On a phone that cannot recognise English on the device it says so instead.

```bash
cd example
flutter create --platforms=android,ios .
flutter run
```

`flutter create` adds the platform folders once; it leaves `lib/` and `pubspec.yaml` as they are. On iOS, add `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` to `ios/Runner/Info.plist` before the first run, or iOS ends the app when it asks for the permission.
