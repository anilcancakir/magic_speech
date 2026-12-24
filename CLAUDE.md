# Magic Speech Plugin

On-device speech to text for Flutter on Android, iOS and macOS: push to talk (`Speech.listen`) and a wake phrase (`Speech.wake`) over the package's own native recognisers, with `FakeSpeech` for tests. It depends on `magic` for `MagicPlatform.isTvOS` only (no provider, no Magic boot) and on no other speech package.

**Version:** 1.0.0 · **Dart:** >=3.13.0 · **Flutter:** >=3.47.0 · The invariant every change keeps: the audio never leaves the device, and where that cannot be guaranteed the answer is "not supported".

## Commands

| Command | Description |
|---------|-------------|
| `flutter test --coverage`, `flutter analyze --no-fatal-infos`, `dart format .`, `flutter pub publish --dry-run` | Tests, static analysis, format, pre-publish check |
| `python3 tool/check-docs.py` | Docs gate; run it after any `doc/` change |
| `cd <app>/android && ./gradlew :magic_speech:testDebugUnitTest` | Android unit tests, from an app that uses the package |

The Apple half's four test programs need no phone, as `ci.yml` runs them (`S=darwin/magic_speech/Sources/magic_speech`):

```bash
swiftc $S/Transcript.swift test/darwin/main.swift -o /tmp/transcript && /tmp/transcript
swiftc $S/LevelMeter.swift $S/SilenceGate.swift test/darwin/levels/main.swift -o /tmp/levels && /tmp/levels
swiftc $S/AudioFeed.swift test/darwin/feed/main.swift -o /tmp/feed && /tmp/feed
swiftc $S/LevelMeter.swift $S/SilenceGate.swift $S/Transcript.swift $S/RoundClock.swift $S/RoundText.swift test/darwin/rounds/main.swift -o /tmp/rounds && /tmp/rounds
```

The rest of the native halves has no test: after a change under `android/` or `darwin/`, build an app that depends on the package by path (`flutter build apk --debug`, `flutter build ios --no-codesign --debug`, `flutter build macos --debug`).

## Architecture

```
lib/
├── magic_speech.dart            # Barrel export, the only public runtime API
├── cli.dart                     # Flutter-free barrel: the dowel provider only
└── src/
    ├── facades/                 # speech.dart (static facade, owns the contract), fake_speech.dart
    ├── recognisers/             # speech_recogniser.dart (interface), device_recogniser.dart (rules of a listen, native channel)
    ├── wake/                    # wake_session.dart (rules of a wake, shared with the fake), wake_matcher.dart, options, request, handlers
    ├── speech_options.dart, speech_failure.dart, speech_permission.dart
    └── cli/                     # MagicSpeechDowelProvider; imports `dart:` and the dowel barrel only
android/                         # Kotlin: MagicSpeechPlugin, Listen, Wake (AudioFeed pipes the microphone to one recognition after the other); JVM tests in src/test/
darwin/                          # iOS and macOS Swift: MagicSpeechPlugin, Listen, Wake, Microphone, AudioFeed, RoundClock, RoundText
install.yaml                     # Post-install message only
example/                         # Dictation and wake phrase; `flutter create` adds the platform folders
doc/                             # User docs, published by the docs site: getting-started/, basics/, guides/
skills/magic-speech/             # Agent skill, installed with `npx skills add anilcancakir/magic_speech`
```

## Native Contract

One `MethodChannel`, `magic_speech`. The native halves open and close a microphone and report; Dart decides when a listen ends, which words are final, what a wake phrase is and what the app hears. `<rec>` is `hints, punctuation, task, maskOffensiveWords, otherAudio, bluetooth, haptics`; each half ignores what it cannot honour. Durations are milliseconds; `id` needs 64 bits.

| Direction | Method | Arguments | Answer |
|-----------|--------|-----------|--------|
| Dart to native | `reset` | none | null; the first call of a Dart side, closes a microphone left open before a hot restart |
| Dart to native | `isSupported`, `isWakeSupported` | `localeId` | `bool` |
| Dart to native | `hasPermission`, `prepare` | none | `bool`; the name of a `SpeechPermission` |
| Dart to native | `listen` | `{id, localeId, listenFor, pauseFor, endOnSilence, <rec>, levels}` | null once the microphone is open (Android: also behind an `end` that came first); a platform error when it is not, `unavailable` when the device cannot recognise the locale itself, any other code is `interrupted`. The native half closes the microphone after `listenFor` by itself |
| Dart to native | `wake` | `{id, localeId, phrases, silence, <rec>, levels}` | as `listen`; `phrases` includes the aliases |
| Dart to native | `wakeCommand` | `{id, on}` | null; while on, a `silence` ends the round |
| Dart to native | `wakeFinish` | `{id}` | null; ends the round, whose final text still follows |
| Dart to native | `stop`, `cancel` | `id` | null, also for an id that is not the current one; a wake is closed with `cancel` |
| Native to Dart | `words` | `{id, words, isFinal}` | final words are the last report of the id |
| Native to Dart | `phrase` | `{id, round, words, closes, isFinal}` | the open phrase of a round; `closes`: no later report revises it; `isFinal`: the round is over |
| Native to Dart | `level` | `{id, level}` | 0..1 as a floating point number (Dart reads a `double`), only when `levels` |
| Native to Dart | `end` | `{id, failure}` | `failure` is null for a microphone that closed (silence, no match, a call), else a `SpeechFailure` name |

A native half reports nothing about an id that is not the current one, closes the microphone before it reports the end, and never logs. It answers `unavailable` only when a retry cannot help: the app hides its button then, and offers a retry on `interrupted`.

## Post-Change Checklist

Sync **before committing**; a change is not done while one of these is stale:

1. **`CHANGELOG.md`**: Add entry under `[Unreleased]` section
2. **`README.md`, `llms.txt` and the `doc/` pages**: Update if features, API, or usage changes
3. **`skills/magic-speech/SKILL.md`**: Update when the API, a rule or a gotcha changes; its `version:` moves with the release
4. **`CLAUDE.md`**: Update the architecture tree when files move
5. **`example/`**: Keep `lib/main.dart` calling the real API

## Development Flow (TDD)

Red, green, refactor: write a failing test, the minimum code to pass it, then clean up with the tests green. The tests, `flutter analyze` and `dart format .` stay clean after every change.

## Testing

- `test/support/fake_speech_platform.dart` stands in for both native halves: it holds an answer back with `gates`, fails with `broken`, and reports with any id
- A test of the web passes `DeviceRecogniser(isWeb: true)`; one of tvOS sets `MagicPlatform.debugTvOSOverride` and resets it
- A listen and a wake run timers: `testWidgets` and `pump`; reset `debugDefaultTargetPlatformOverride` inside the body

## Key Gotchas

Platform traps are also commented where they bite (`Microphone.swift`, `Listen.swift`, `Listen.kt`, `device_recogniser.dart`): read the comment before changing that code.

| Mistake | Fix |
|---------|-----|
| Calling `SpeechRecognizer.createSpeechRecognizer` on Android | It may be a network recogniser. Only `createOnDeviceSpeechRecognizer`, API 31 and later |
| Reading `defaultTargetPlatform` alone to know the device | flutter-tvos reports an Apple TV as iOS, where the native half does not exist. Ask `MagicPlatform.isTvOS` first |
| Running two `SFSpeechRecognizer` tasks in one process | A second ends the first with `kAFAssistantErrorDomain` 1110. Rounds of a wake never overlap; cancel the old task before the next starts |
| Keeping one Apple round open through a conversation | It hears a phrase worse once it has heard speech, so `RoundClock` replaces a round at the next short quiet |
| Letting a block on the audio queue be the last to hold the engine | `AudioFeed` knows nothing of the engine |
| Destroying the last Android recogniser before the next one connects | Android unbinds the recognition service with the last one and cuts off a new one at that moment, so `OnDeviceRecognizers` gives them back late |
| Relative paths in `pubspec_overrides.yaml` | Use absolute ones; the file is never committed |

## Release

1. Open a `release:` PR that bumps `pubspec.yaml`, `darwin/magic_speech.podspec`, `android/build.gradle.kts`, `skills/magic-speech/SKILL.md`, the version placeholder in `.github/ISSUE_TEMPLATE/bug_report.yml` and the `Version:` line above, and promotes `[Unreleased]` in `CHANGELOG.md`.
2. After it merges, tag the merge commit with the bare version (no `v`). `publish.yml` runs from the tag; the pub.dev Admin tab holds repository `anilcancakir/magic_speech`, tag pattern `{{version}}` and push events only.
3. A failed `validate` is fixed forward: delete the tag, fix it on a PR and tag the new merge commit. If only `github-release` fails after pub.dev accepted the version, "Re-run failed jobs", or `gh release create <tag> --title <tag> --latest --verify-tag --notes-file <file>`.
4. The first publish (1.0.0) is a manual `flutter pub publish`, since tag-triggered OIDC cannot create a package.

## CI

- `ci.yml`: analyze, format and tests; `Build android`, `Build ios` and `Build macos` build a `flutter create` app with `example/lib/main.dart` against the package by path, Android before its unit tests, the Apple jobs through both `Package.swift` and the podspec, iOS after the Swift programs
- `changelog.yml`: a PR that changes `lib/`, `android/`, `darwin/` or `install.yaml` must change `CHANGELOG.md` (Dependabot, `release:` and `skip-changelog` are exempt)
- `docs-link-check.yml`: `tool/check-docs.py` and lychee. `publish.yml`: version stamps, checks, pana 160/160, OIDC publish, GitHub Release, registry sync
