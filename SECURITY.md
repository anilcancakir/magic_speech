# Security Policy

## Supported Versions

Only the latest published version receives fixes.

## Reporting a Vulnerability

Report it through GitHub's private vulnerability reporting:
**[Open a private vulnerability report](https://github.com/anilcancakir/magic_speech/security/advisories/new)**

The report stays confidential until a fix is ready. Include the affected version, the platform, and the steps to reproduce.

## Scope

This policy covers the `magic_speech` package: the `Speech` facade and the Android, iOS and macOS code that keeps a listen and a wake on the device. A way to make `Speech.listen` or `Speech.wake` send audio off the device, keep the microphone open after a listen ended or a wake was paused or ended, hand the app what was said while a wake waited beyond the phrase that lit and its command, or write words to a log is a vulnerability here. Issues in the Flutter SDK belong to its maintainers.
