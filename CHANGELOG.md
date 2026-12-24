# Changelog

All notable changes to this project will be documented in this file.

## [Unreleased]

### Added

- **Initial release.** On-device speech to text for dictation on Android and iOS, with the package's own native code over `SpeechRecognizer.createOnDeviceSpeechRecognizer` and `SFSpeechRecognizer`. Requires Dart 3.13 and Flutter 3.47.
- `Speech.isSupported`, which asks the platform whether it recognises a locale on the device itself (Android 12 and later, iOS), without a permission prompt. Android 13 and later answer for the installed languages, Android 12 for the phone as a whole. False on the web, on tvOS (told apart from iOS through `MagicPlatform.isTvOS` of `magic`) and on every other platform.
- `Speech.hasPermission` and `Speech.prepare`, which answers `granted`, `denied`, `unavailable` or `interrupted` (`SpeechPermission`). An iOS restriction on speech recognition is `unavailable` and a cancelled Android prompt `interrupted`, not `denied`.
- `Speech.listen`, `Speech.stop` and `Speech.cancel`. A listen refuses with `SpeechFailure.unavailable` where the phone cannot recognise on the device, with no network fallback, and ends exactly once: with `onDone`, or with `onFailure` (`nothingHeard`, `permissionDenied`, `unavailable`, or `interrupted` for one that a retry may save). A silence or leaving the app ends it with the words so far as the final ones. The package logs no words.
- `Speech.fake`, whose `FakeSpeech` plays the words, the end or a failure of a listen in a test and records what the app asked for.
- The Android manifest entries (`RECORD_AUDIO`, the recogniser query, the microphone as an optional feature), merged into the app by Gradle.
- `install.yaml` for `dart run magic:dowel plugin:install magic_speech`, which lists the two iOS usage strings the app has to write.
