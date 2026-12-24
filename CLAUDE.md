# Magic Speech Plugin

On-device speech to text for dictation in Flutter apps on Android and iOS: the `Speech` facade over the package's own small native recognisers, which never use a network one, and `FakeSpeech` for tests. It depends on `magic` for `MagicPlatform.isTvOS` only, so it needs no provider and no Magic boot, and on no other speech package.

**Version:** 1.0.0 · **Dart:** >=3.13.0 · **Flutter:** >=3.47.0

The invariant every change keeps: the audio never leaves the device, and where that cannot be guaranteed the answer is "not supported".

## Commands

| Command | Description |
|---------|-------------|
| `flutter test --coverage` | Run all tests with coverage |
| `flutter analyze --no-fatal-infos` | Static analysis |
| `dart format .` | Format all code |
| `flutter pub publish --dry-run` | Pre-publish check |
| `python3 tool/check-docs.py` | Docs structure, links, fragments and ToC anchors; run it after any `doc/` change |
| `swiftc ios/magic_speech/Sources/magic_speech/Transcript.swift test/ios/main.swift -o /tmp/transcript && /tmp/transcript` | Test how iOS results become one transcript; needs no phone |

The rest of the native halves has no test: after a change under `android/` or `ios/`, build an app that depends on the package by path (`flutter build apk --debug`, `flutter build ios --no-codesign --debug`), as `ci.yml` does.

## Architecture

```
lib/
├── magic_speech.dart            # Barrel export, the only public runtime API
├── cli.dart                     # Flutter-free barrel: the dowel provider only
└── src/
    ├── facades/speech.dart      # Speech: static facade, owns the contract in its doc comments
    ├── facades/fake_speech.dart # What Speech.fake() installs: plays a listen, records, asserts
    ├── recognisers/speech_recogniser.dart  # The interface behind the facade (not exported) and SpeechWordsListener
    ├── recognisers/device_recogniser.dart  # The phone: the rules of a listen (ids, timers, final words, one end) over the native channel
    ├── speech_failure.dart, speech_permission.dart
    └── cli/                     # MagicSpeechDowelProvider (no commands; plugin:install needs it)

android/                         # MagicSpeechPlugin.kt (channel, permission), Listen.kt (one microphone), InstalledLanguages.kt, and the manifest entries Gradle merges into the app
ios/                             # MagicSpeechPlugin.swift (channel, permission), Listen.swift (one microphone), Transcript.swift (phrases into words, plain values), podspec, Package.swift
install.yaml                     # Post-install message only
example/                         # One dictation button; `flutter create` adds the platform folders
doc/                             # User docs, published by the docs site: getting-started/, basics/, guides/
skills/magic-speech/             # Agent skill, installed with `npx skills add anilcancakir/magic_speech`
tool/check-docs.py               # Offline docs gate, run by docs-link-check.yml
```

## Native Contract

One `MethodChannel`, `magic_speech`. The native halves only open and close a microphone and report; Dart decides when a listen ends, which words are final, and what the app hears.

| Direction | Method | Arguments | Answer |
|-----------|--------|-----------|--------|
| Dart to native | `reset` | none | null; the first call of a Dart side, closes a listen left open by one before a hot restart |
| Dart to native | `isSupported` | `localeId` | `bool` |
| Dart to native | `hasPermission`, `prepare` | none | `bool`; the name of a `SpeechPermission` |
| Dart to native | `listen` | `{id, localeId, listenFor, pauseFor}` (milliseconds; `id` needs 64 bits) | null once the microphone is open, a platform error when it is not: code `unavailable` when the phone does not recognise the locale on the device, any other code is `interrupted`. The native half closes the microphone after `listenFor` by itself |
| Dart to native | `stop`, `cancel` | `id` | null, also for an id that is not the current one |
| Native to Dart | `words` | `{id, words, isFinal}` | none; final words are the last report of the id |
| Native to Dart | `end` | `{id, failure}` | none; `failure` is null for a microphone that closed (silence, no match, a call), else the name of a `SpeechFailure` |

A native half reports nothing about an id that is not the current one, closes the microphone before it reports the end, and never logs.

An app hides its button on `unavailable` and offers a retry on `interrupted`, so a native half answers `unavailable` only when it knows that a retry cannot help.

## Post-Change Checklist

After any source code change, sync **before committing**. A change is not done while one of these is stale:

1. **`CHANGELOG.md`**: Add entry under `[Unreleased]` section
2. **`README.md`, `llms.txt` and the `doc/` pages**: Update if features, API, or usage changes
3. **`skills/magic-speech/SKILL.md`**: Update when the API, a rule or a gotcha changes; its `version:` moves with the release, and the publish check compares it with the tag
4. **`CLAUDE.md`**: Update the architecture tree when files move
5. **`example/`**: Keep `lib/main.dart` calling the real API

## Development Flow (TDD)

Every feature, fix, or refactor goes through red-green-refactor: write a failing test, write the minimum code to pass it, then clean up with the tests green. No production code without a failing test first; `flutter test`, `flutter analyze` and `dart format .` stay clean after every change.

## Testing

- `test/support/fake_speech_platform.dart` stands in for both native halves on the `magic_speech` channel: it answers the calls, holds an answer back with `gates`, fails with `broken`, and reports `words` and `end` with any id
- `kIsWeb` is a constant, so a test of the web passes `DeviceRecogniser(isWeb: true)`
- A test of tvOS sets `MagicPlatform.debugTvOSOverride` and resets it in the teardown
- A listen runs timers, so test it in `testWidgets` and move time with `pump`; reset `debugDefaultTargetPlatformOverride` inside the body
- Tests mirror `lib/src/` in `test/`; `test/cli/` asserts the CLI tree imports no UI toolkit and not the runtime barrel

## Key Gotchas

| Mistake | Fix |
|---------|-----|
| Calling `SpeechRecognizer.createSpeechRecognizer` on Android | It may be a network recogniser. Only `createOnDeviceSpeechRecognizer`, API 31 and later |
| Reading `defaultTargetPlatform` alone to know the phone | flutter-tvos reports an Apple TV as iOS, where the native half does not exist. Ask `MagicPlatform.isTvOS` first |
| Checking one `SFSpeechRecognizer` and listening with another | The answer belongs to the instance. `Listen.recognizer(for:)` makes the one that is checked and used |
| Trusting that `SFSpeechRecognizer(locale:)` speaks that locale | iOS falls back to the keyboard's language. Compare `locale.languageCode` |
| Taking an iOS result as everything heard | iOS may start over after a pause. `Transcript` keeps the phrases before it: told by the metadata and the times of a result, and by its text before iOS 18 |
| Observing an audio notification with `queue: .main`, or taking a strong `self` in its block | The poster waits for the main queue while that deallocates the engine, which waits for the poster: a deadlock. No queue, and only `DispatchQueue.main.async` in the block. `closeMicrophone` keeps the engine for a second for the same reason |
| Ending a listen on every iOS route change | Opening the microphone changes the route itself. Only a device that came or went ends it |
| Installing the tap with an empty format | `installTap` raises an Objective-C exception, which Swift cannot catch. Check the sample rate and the channels first |
| Reading an Android error after `stop` as a failure | A recogniser stopped before it was ready reports `ERROR_CLIENT`. Once a listen is closing, any end keeps the words |
| Calling the app from inside the channel handler | The channel catches what the callback throws. `_heardFromPhone` reports in a microtask |
| Writing the iOS usage strings from `install.yaml` | The words are the app's, and a second install would replace them. The post-install message lists the keys |
| Importing Flutter or the runtime barrel from `lib/src/cli/` | The dowel dispatcher is a pure Dart process; the CLI tree imports `dart:` libraries and the dowel barrel only |
| Relative paths in `pubspec_overrides.yaml` | Use absolute ones; the file is never committed |

## Release

1. Open a `release:` PR that bumps `pubspec.yaml`, `ios/magic_speech.podspec`, `android/build.gradle.kts`, `skills/magic-speech/SKILL.md`, the version placeholder in `.github/ISSUE_TEMPLATE/bug_report.yml` and the `Version:` line above, and promotes `[Unreleased]` in `CHANGELOG.md`.
2. After it merges, tag the merge commit with the bare version (`git tag <version> && git push origin <version>`, no `v`). `publish.yml` runs from the tag; the pub.dev Admin tab holds repository `anilcancakir/magic_speech`, tag pattern `{{version}}` and push events only.
3. A failed `validate` is fixed forward: delete the tag (`git push --delete origin <tag>` and `git tag -d <tag>`), fix it on a PR and tag the new merge commit. If only `github-release` fails after pub.dev accepted the version, use "Re-run failed jobs" (never "Re-run all jobs") or `gh release create <tag> --title <tag> --latest --verify-tag --notes-file <file>`.

The first publish (1.0.0) is a manual `flutter pub publish`, since tag-triggered OIDC cannot create a package.

## CI

- `ci.yml`: push/PR → `flutter pub get` → `flutter analyze --no-fatal-infos` → `dart format --set-exit-if-changed` → `flutter test --coverage` → codecov upload
- `ci.yml`, `Build android` and `Build ios`: an app made by `flutter create` that depends on the package by path, built in debug; the iOS job runs the transcript test first, and builds through `Package.swift` and then through the podspec
- `changelog.yml`: a PR that changes `lib/`, `android/`, `ios/` or `install.yaml` must also change `CHANGELOG.md`; Dependabot, `release:` PRs and the `skip-changelog` label are exempt
- `docs-link-check.yml`: every PR runs `python3 tool/check-docs.py` and an offline lychee pass; Mondays an external-link pass
- `publish.yml`: tag on master → version stamps (tag, pubspec, podspec, build.gradle.kts, skill) → analyze, format, test, dry-run, pana 160/160, changelog section → OIDC publish → GitHub Release → registry sync
