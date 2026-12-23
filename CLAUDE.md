# Magic Speech Plugin

On-device speech to text for dictation in Flutter apps on Android and iOS: the `Speech` facade over `speech_to_text`, with a native check that keeps every listen on the device, and `FakeSpeech` for tests. The package does not depend on `magic`.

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

The native halves have no test here: build an app that depends on the package by path (`flutter build apk --debug`, `flutter build ios --no-codesign --debug`) after a change under `android/` or `ios/`.

## Architecture

```
lib/
├── magic_speech.dart            # Barrel export, the only public runtime API
├── cli.dart                     # Flutter-free barrel: the dowel provider only
└── src/
    ├── facades/speech.dart      # Speech: static facade, owns the contract in its doc comments
    ├── facades/fake_speech.dart # What Speech.fake() installs: plays a listen, records, asserts
    ├── recognisers/speech_recogniser.dart  # The interface behind the facade (not exported) and SpeechWordsListener
    ├── recognisers/device_recogniser.dart  # The phone: on-device check, permission, one listen at a time over speech_to_text
    ├── speech_failure.dart, speech_permission.dart
    └── cli/                     # MagicSpeechDowelProvider (no commands; plugin:install needs it)

android/                         # MagicSpeechPlugin.kt (isAvailable) and the manifest entries Gradle merges into the app
ios/                             # MagicSpeechPlugin.swift (isAvailable per locale), podspec, Package.swift
install.yaml                     # Post-install message only
example/                         # One dictation button; `flutter create` adds the platform folders
doc/                             # User docs, published by the docs site: getting-started/, basics/, guides/
skills/magic-speech/             # Agent skill, installed with `npx skills add anilcancakir/magic_speech`
tool/check-docs.py               # Offline docs gate, run by docs-link-check.yml
```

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

- `test/support/fake_speech_platform.dart` stands in for the native half of `speech_to_text` (its platform interface) and reports in the order the real Kotlin and Swift code does; fake `magic_speech/on_device` through `TestDefaultBinaryMessenger`
- `SpeechToText()` is a singleton that stays initialised for the whole isolate: a `DeviceRecogniser` test passes `SpeechToText.withMethodChannel()`, and only `test/facades/speech_test.dart` goes through the singleton
- A listen runs timers, so test it in `testWidgets` and move time with `pump`; reset `debugDefaultTargetPlatformOverride` inside the body
- Tests mirror `lib/src/` in `test/`; `test/cli/` asserts the CLI tree imports no UI toolkit and not the runtime barrel

## Key Gotchas

| Mistake | Fix |
|---------|-----|
| Trusting `onDevice: true` of `speech_to_text` on Android | It falls back to a networked recogniser when the phone has no on-device one. `listen` asks `isSupported` first, every time |
| Ending a listen on the `done` or `notListening` status | Both native halves send it before the error that explains it, and before a late final word. The listen waits `_lastWordsWithin` for one of them |
| Waiting for an error after `stop` | `speech_to_text` drops every error once the app stopped; the timer ends such a listen with `onDone` |
| Shortening `_lastWordsWithin` below two seconds | `speech_to_text` turns the last partial words into final ones after two seconds; a shorter wait ends the listen before them |
| Trusting that `SpeechToText.listen` started | It hides a `false` from the phone, which then reports nothing. Check `isListening` after the call |
| Trusting `initialize` for the permission on iOS | It answers true while the microphone is refused. `prepare` reads `hasPermission` afterwards |
| Passing the listeners to `SpeechToText.initialize` | It ignores them when it ran before. Set `errorListener` and `statusListener` |
| Writing the iOS usage strings from `install.yaml` | The words are the app's, and a second install would replace them. The post-install message lists the keys |
| Promising that no words are logged on iOS | `speech_to_text` 7.5.0 logs each result at debug level; the docs say so. Check it at every bump |
| Importing Flutter or the runtime barrel from `lib/src/cli/` | The dowel dispatcher is a pure Dart process; the CLI tree imports `dart:` libraries and the dowel barrel only |
| Relative paths in `pubspec_overrides.yaml` | Use absolute ones; the file is never committed |

## Release

1. Open a `release:` PR that bumps `pubspec.yaml`, `ios/magic_speech.podspec`, `skills/magic-speech/SKILL.md`, the version placeholder in `.github/ISSUE_TEMPLATE/bug_report.yml` and the `Version:` line above, and promotes `[Unreleased]` in `CHANGELOG.md`.
2. After it merges, tag the merge commit with the bare version (`git tag <version> && git push origin <version>`, no `v`). `publish.yml` runs from the tag; the pub.dev Admin tab holds repository `anilcancakir/magic_speech`, tag pattern `{{version}}` and push events only.
3. A failed `validate` is fixed forward: delete the tag (`git push --delete origin <tag>` and `git tag -d <tag>`), fix it on a PR and tag the new merge commit. If only `github-release` fails after pub.dev accepted the version, use "Re-run failed jobs" (never "Re-run all jobs") or `gh release create <tag> --title <tag> --latest --verify-tag --notes-file <file>`.

The first publish (1.0.0) is a manual `flutter pub publish`, since tag-triggered OIDC cannot create a package.

## CI

- `ci.yml`: push/PR → `flutter pub get` → `flutter analyze --no-fatal-infos` → `dart format --set-exit-if-changed` → `flutter test --coverage` → codecov upload
- `changelog.yml`: a PR that changes `lib/`, `android/`, `ios/` or `install.yaml` must also change `CHANGELOG.md`; Dependabot, `release:` PRs and the `skip-changelog` label are exempt
- `docs-link-check.yml`: every PR runs `python3 tool/check-docs.py` and an offline lychee pass; Mondays an external-link pass
- `publish.yml`: tag on master → version stamps (tag, pubspec, podspec, skill) → analyze, format, test, dry-run, pana 160/160, changelog section → OIDC publish → GitHub Release → registry sync
