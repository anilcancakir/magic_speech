# Security Policy

## Supported Versions

Only the latest published version receives fixes.

## Reporting a Vulnerability

Report it through GitHub's private vulnerability reporting:
**[Open a private vulnerability report](https://github.com/anilcancakir/magic_speech/security/advisories/new)**

The report stays confidential until a fix is ready. Include the affected version, the platform, and the steps to reproduce.

## Scope

This policy covers the `magic_speech` package: the `Speech` facade and the platform check that keeps a listen on the device. A way to make `Speech.listen` send audio off the phone is a vulnerability here, whichever package causes it. Other issues in `speech_to_text` and the Flutter SDK belong to their maintainers.
