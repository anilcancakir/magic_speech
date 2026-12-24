# Security Policy

## Supported Versions

Only the latest published version receives fixes.

## Reporting a Vulnerability

Report it through GitHub's private vulnerability reporting:
**[Open a private vulnerability report](https://github.com/anilcancakir/magic_speech/security/advisories/new)**

The report stays confidential until a fix is ready. Include the affected version, the platform, and the steps to reproduce.

## Scope

This policy covers the `magic_speech` package: the `Speech` facade and the Android and iOS code that keeps a listen on the device. A way to make `Speech.listen` send audio off the phone, keep the microphone open after a listen ended, or write the words to a log is a vulnerability here. Issues in the Flutter SDK belong to its maintainers.
