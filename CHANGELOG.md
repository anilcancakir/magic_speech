# Changelog

All notable changes to this project will be documented in this file.

## [Unreleased]

## [1.1.0] - 2026-12-30

### Changed

- **magic 2 is allowed: the range is `>=1.3.0 <3.0.0`.** Nothing changes for an app that stays on magic 1. An app that moves to magic 2 reads its upgrade guide first. (`pubspec.yaml`)

## [1.0.0] - 2026-12-25

### Added

- **Initial release, 1.0.0.** On-device speech to text on Android, iOS and macOS, with the package's own native code over `SpeechRecognizer.createOnDeviceSpeechRecognizer` and `SFSpeechRecognizer`: push to talk that writes text (`Speech.listen`) and a wake phrase for hands-free talk (`Speech.wake`). Requires Dart 3.13 and Flutter 3.47.
- `Speech.isSupported` and `Speech.isWakeSupported`, which ask the platform whether the device recognises a locale itself, without a permission prompt. Android 12 and later (13 and later for a wake, with the language installed), iOS 15.0 and later, macOS 12.0 and later; Android 13 and later answer for the installed languages, Android 12 for the phone as a whole. False on the web, on tvOS (told apart from iOS through `MagicPlatform.isTvOS` of `magic`) and on every other platform.
- `Speech.hasPermission` and `Speech.prepare`, which answers `granted`, `denied`, `unavailable` or `interrupted` (`SpeechPermission`). A restriction on speech recognition is `unavailable` and a cancelled Android prompt `interrupted`, not `denied`.
- `Speech.listen`, `Speech.stop` and `Speech.cancel`, with `onWords`, `onOpen` and `onLevel`. A listen refuses with `SpeechFailure.unavailable` where the device cannot recognise itself, with no network fallback, and ends exactly once: with `onDone`, or with `onFailure` (`nothingHeard`, `permissionDenied`, `unavailable`, or `interrupted` for one that a retry may save). A silence or leaving the app ends it with the words so far as the final ones. The package logs no words.
- `SpeechOptions`, set for one call or for the app with `Speech.defaults`: `listenFor`, `pauseFor`, `endOnSilence` (off for a button the person holds), `hints`, `punctuation`, `task`, `maskOffensiveWords`, `otherAudio`, `bluetooth` and `haptics`, each honoured on the platforms its doc comment names.
- `Speech.wake`, which waits for the app's own phrase while the app is on screen: `WakeListen` with `state`, `pause`, `resume` and `stop`; `onWake`, `onWords`, `onCommand`, `onDismiss`, `onFailure` and `onLevel`; `WakeOptions` for the silence, the waiting times, eager and strict matching and aliases. It refuses where the device cannot do it, and gives the microphone to every listen.
- `Speech.fake`, whose `FakeSpeech` plays the words, the level, the end or a failure of a listen and the texts of a wake in a test, and records what the app asked for.
- The Android manifest entries (`RECORD_AUDIO`, the recogniser query, the microphone as an optional feature), merged into the app by Gradle.
- `install.yaml` for `dart run magic:dowel plugin:install magic_speech`, which lists the usage strings and the macOS entitlement the app has to add.
