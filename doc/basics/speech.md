# Speech

Turn speech into text on the device itself with the `Speech` facade: check the device, ask for the permission, listen with your own options, and handle the one way each listen ends.

- [Basic Usage](#basic-usage)
- [Quick Reference](#quick-reference)
- [Support](#support)
- [Permission](#permission)
- [Listening](#listening)
- [Options](#options)
- [Push to Talk](#push-to-talk)
- [How a Listen Ends](#how-a-listen-ends)
- [A Dictation Field](#a-dictation-field)
- [Privacy](#privacy)
- [Gotchas](#gotchas)
- [Related Documentation](#related-documentation)

<a name="basic-usage"></a>
## Basic Usage

```dart
import 'package:flutter/widgets.dart';
import 'package:magic_speech/magic_speech.dart';

Future<void> dictate(TextEditingController field) async {
  if (!await Speech.isSupported('en_US')) return;

  await Speech.listen(
    localeId: 'en_US',
    onWords: (String words, bool isFinal) => field.text = words,
    onFailure: (SpeechFailure failure) => print(failure.name),
    onDone: () => print('The microphone is closed.'),
  );
}
```

`Speech` is a static facade over the recogniser of the device, on Android, iOS and macOS. The `Future` of `listen` completes when the microphone is open or the listen was refused, not when the person has finished speaking: the callbacks report that. For hands-free use after a phrase of your own, see [Wake Phrase](wake-phrase.md).

<a name="quick-reference"></a>
## Quick Reference

| Member | Returns | Meaning |
|:-------|:--------|:--------|
| `Speech.isSupported(localeId)` | `Future<bool>` | Whether the device itself recognises the locale. |
| `Speech.hasPermission()` | `Future<bool>` | Whether the permission is there already. |
| `Speech.prepare()` | `Future<SpeechPermission>` | Asks for the permission the first time. |
| `Speech.listen({localeId, onWords, onFailure, onDone, onOpen, onLevel, options})` | `Future<void>` | Opens the microphone. |
| `Speech.stop()` | `Future<void>` | Closes the microphone and lets the final words arrive. |
| `Speech.cancel()` | `Future<void>` | Closes the microphone and throws away what was heard. |
| `Speech.defaults` | `SpeechOptions` | The options every listen and wake starts from. |
| `Speech.isWakeSupported(localeId)`, `Speech.wake(...)` | `Future<bool>`, `Future<WakeListen>` | Waiting for a phrase: see [Wake Phrase](wake-phrase.md). |
| `Speech.fake({supported, wakeSupported, permission, granted})`, `Speech.unfake()` | `FakeSpeech`, `void` | Replaces the device in a test, and puts it back. |

<a name="support"></a>
## Support

`isSupported` asks no permission, so call it when the screen opens and show the microphone button only when it answers `true`. `localeId` is a language and a region, `en_US` or `tr_TR`.

| Platform | What it answers |
|:---------|:----------------|
| iOS 15.0 and later, macOS 12.0 and later | Whether the device recognises this language itself. The region is not compared |
| Android 13 and later | Whether the phone has an on-device recogniser and this language is installed for this region |
| Android 12 | Whether the phone has an on-device recogniser at all, whatever the locale |
| Android 11 and older | `false` |
| Web, Windows, Linux, tvOS | `false` |

Android has the languages as separate downloads. The person installs them in the system settings or in the system's own download dialog; the package downloads none. On Android 12, and where the recogniser does not list its languages, a phone that has the recogniser but not the language answers `true` here, and only the listen finds out. It fails with `SpeechFailure.unavailable`, so hide the button then; `isSupported` keeps answering `true`. A recogniser that does not name the language as the reason makes it `SpeechFailure.interrupted` instead, on every try: when a retry fails the same way, say that the language may be missing on the phone.

<a name="permission"></a>
## Permission

`prepare` asks for the microphone, and on iOS and macOS for speech recognition as well. Once the person has allowed it, `prepare` answers without a prompt. After a refusal iOS and macOS never ask again, and Android asks once more.

| `SpeechPermission` | Meaning |
|:-------------------|:--------|
| `granted` | The device is ready to listen. |
| `denied` | The microphone or speech recognition is refused. The person can change it in the system settings. |
| `unavailable` | There is nothing to allow or refuse: no recogniser, a restriction (Screen Time, a managed device) on an iPhone or a Mac, or a platform other than Android, iOS and macOS. |
| `interrupted` | Android closed the prompt before it was answered, or had no screen of the app to show it on. Asking again may work. |

`listen` calls `prepare` itself. Call it on your own when you want to explain the prompt first: `hasPermission` tells whether one is about to come.

```dart
import 'package:magic_speech/magic_speech.dart';

Future<bool> readyToDictate(Future<void> Function() explain) async {
  if (!await Speech.hasPermission()) await explain();

  return await Speech.prepare() == SpeechPermission.granted;
}
```

<a name="listening"></a>
## Listening

| Argument | Meaning |
|:---------|:--------|
| `localeId` | The language to recognise, for example `en_US`. |
| `onWords(words, isFinal)` | Everything heard so far, not only the new words. The recogniser may change earlier words as it hears more. `isFinal` is true at most once, on the last call. |
| `onFailure(failure)` | The listen ended without finishing. |
| `onDone()` | The microphone closed and nothing more is coming. |
| `onOpen()` | The microphone is open. It runs before any `onWords`, and never for a listen that did not get that far. |
| `onLevel(level)` | How loud the microphone is, from 0 (quiet) to 1 (loud), about ten times a second, and never after the listen ended. For a level meter. |
| `options` | A `SpeechOptions`: how this listen is run. See [Options](#options). |

The microphone closes by itself after `listenFor`, after a silence of `pauseFor`, or sooner when the device decides so. `stop` closes it at once: the final words and then `onDone` arrive within two and a half seconds.

A listen does not go on behind another app: leaving the app ends it. An app that only lost the focus, or shows a system prompt, keeps listening. On iOS a phone call ends it too, and so does a headset that is plugged in or removed. On macOS a change of the input device ends it, and so does the app's window going out of sight, behind other windows or in another Space. The words so far are the final ones then.

<a name="options"></a>
## Options

`SpeechOptions` says how a listen is run. Set it for the whole app with `Speech.defaults`, and for one call with `options`; a field left out takes the value of `Speech.defaults`, and after that the built-in one (`SpeechOptions.builtIn`).

```dart
import 'package:magic_speech/magic_speech.dart';

void setUpSpeech() {
  Speech.defaults = const SpeechOptions(
    punctuation: true,
    hints: <String>['Kalem'],
  );
}

Future<void> listenForSearch(void Function(String words) search) {
  return Speech.listen(
    localeId: 'en_US',
    options: const SpeechOptions(
      task: SpeechTask.search,
      pauseFor: Duration(seconds: 2),
    ),
    onWords: (words, isFinal) {
      if (isFinal) search(words);
    },
    onFailure: (failure) => print(failure.name),
    onDone: () {},
  );
}
```

`copyWith` makes a copy of a `SpeechOptions` with some fields replaced. An option that a platform does not honour is ignored there.

| Field | Built in | Platforms | Meaning |
|:------|:---------|:----------|:--------|
| `listenFor` | 60 seconds | Android, iOS, macOS | The longest the microphone stays open. The device may close it sooner. Listens only |
| `pauseFor` | 4 seconds | Android, iOS, macOS | The silence that closes the microphone, the silence before the first word included. Listens only |
| `endOnSilence` | `true` | Android, iOS, macOS | Whether a silence of `pauseFor` closes the microphone. Listens only |
| `hints` | none | iOS and macOS (at most 100), Android 13 and later (best effort) | Words and phrases the recogniser should expect |
| `punctuation` | `false` | iOS 16 and later, macOS 13 and later, Android 13 and later (best effort) | Whether the words come with punctuation |
| `task` | `SpeechTask.dictation` | iOS, macOS | What the speech is for |
| `maskOffensiveWords` | not set: the device's own default | Android 13 and later (best effort) | Whether offensive words are masked |
| `otherAudio` | `OtherAudio.pause` | iOS | What other apps' sound does while the microphone is open |
| `bluetooth` | `true` | iOS | Whether a Bluetooth headset's microphone may be used |
| `haptics` | `false` | iOS | Whether haptics and system sounds play while the microphone is open |

`SpeechTask` values, honoured on iOS and macOS:

| Value | For |
|:------|:----|
| `dictation` | Text as it would be typed |
| `search` | A search query |
| `confirmation` | A short answer such as yes or no |

`OtherAudio` values, honoured on iOS. macOS leaves other apps alone and Android decides by itself:

| Value | Other apps' sound |
|:------|:------------------|
| `pause` | Pauses while the microphone is open |
| `duck` | Plays on, quieter |
| `mix` | Plays on |

<a name="push-to-talk"></a>
## Push to Talk

For a button the person holds, turn `endOnSilence` off, call `listen` on press and `stop` on release:

```dart
import 'package:magic_speech/magic_speech.dart';

Future<void> press(void Function(String words) write) {
  return Speech.listen(
    localeId: 'en_US',
    options: const SpeechOptions(endOnSilence: false),
    onWords: (words, isFinal) => write(words),
    onFailure: (failure) => print(failure.name),
    onDone: () {},
  );
}

Future<void> release() => Speech.stop();
```

`listenFor` still closes the microphone, so raise it for a longer hold. On Android a recognition still ends on a silence of its own; the package starts the next one and joins the text, and what is said in the short gap is lost. A release before the microphone opened runs `onDone` without any `onWords`.

<a name="how-a-listen-ends"></a>
## How a Listen Ends

Every listen ends exactly once, in one of these ways:

| What happened | Callback |
|:--------------|:---------|
| The microphone closed after some words: `stop`, a silence (unless `endOnSilence` is false), `listenFor`, leaving the app | `onWords` with `isFinal` true, then `onDone` |
| `stop` was called and nothing had been heard | `onDone` |
| The microphone closed by itself and nothing had been heard | `onFailure(SpeechFailure.nothingHeard)` |
| The microphone or speech recognition is refused | `onFailure(SpeechFailure.permissionDenied)` |
| This device cannot recognise the locale itself, or a restriction rules speech recognition out | `onFailure(SpeechFailure.unavailable)` |
| The listen could not start this time or broke off: a busy recogniser or microphone, an audio error, a prompt Android cancelled, the app left before the microphone opened | `onFailure(SpeechFailure.interrupted)` |
| `cancel` was called | None |
| Another `listen` was called | None for the first one; the second starts |

What the device reports late about an ended listen is dropped, so it never reaches the next one. A second `listen` right after `stop` drops the last words of the first; wait for its `onDone` to keep them.

Hide the microphone button when `isSupported` is false or a listen fails with `unavailable`: a retry cannot help there. On `interrupted` keep the button and offer a retry. It is also the answer when the device does not say what went wrong.

An iPhone with Dictation switched off can answer `true` to `isSupported` and still end every listen with `interrupted`. When a retry fails the same way on iOS, ask the person to turn on Dictation in Settings > General > Keyboard.

<a name="a-dictation-field"></a>
## A Dictation Field

`onWords` repeats the whole text, so keep what was typed before the listen and write the words after it:

```dart
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:magic_speech/magic_speech.dart';

class NoteField extends StatefulWidget {
  const NoteField({super.key});

  @override
  State<NoteField> createState() => _NoteFieldState();
}

class _NoteFieldState extends State<NoteField> {
  final TextEditingController _note = TextEditingController();
  final FocusNode _focus = FocusNode();

  bool _supported = false;
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  Future<void> _check() async {
    final bool supported = await Speech.isSupported('en_US');
    if (mounted) setState(() => _supported = supported);
  }

  Future<void> _toggle() async {
    if (_listening) return Speech.stop();

    final String typed = _note.text;
    setState(() => _listening = true);
    await Speech.listen(
      localeId: 'en_US',
      onWords: (String words, bool isFinal) => _note.text = '$typed $words'.trim(),
      onFailure: (SpeechFailure failure) => setState(() => _listening = false),
      onDone: () => setState(() => _listening = false),
    );
  }

  @override
  void dispose() {
    unawaited(Speech.cancel()); // No callback reaches this State afterwards.
    _note.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: EditableText(
            controller: _note,
            focusNode: _focus,
            style: const TextStyle(color: Color(0xFF111827)),
            cursorColor: const Color(0xFF111827),
            backgroundCursorColor: const Color(0xFF9CA3AF),
          ),
        ),
        if (_supported)
          GestureDetector(
            onTap: _toggle,
            child: Text(_listening ? 'Stop' : 'Dictate'),
          ),
      ],
    );
  }
}
```

<a name="privacy"></a>
## Privacy

The audio does not leave the device. There is no option for a network recogniser: where the device cannot do it, the listen fails and no microphone opens. What stands behind that differs per platform:

| Platform | What the package does | Who guarantees it |
|:---------|:----------------------|:------------------|
| iOS, macOS | Listens only with a recogniser that reports `supportsOnDeviceRecognition` for this language, and sets `requiresOnDeviceRecognition` on the request | The system, which must not send the audio of such a request over the network |
| Android 12 and later | Uses only the recogniser of `SpeechRecognizer.createOnDeviceSpeechRecognizer`, and asks it to stay offline with `EXTRA_PREFER_OFFLINE` | The on-device recogniser itself. It comes with the phone, and the package cannot look inside it |

This package logs no words, no audio and no locale.

<a name="gotchas"></a>
## Gotchas

| Mistake | Fix |
|:--------|:----|
| Appending `words` to the field on every `onWords` | It is everything heard so far. Write it after the text that was there before the listen. |
| Reading `isSupported` as "this language works" on Android 12 | It speaks for the phone there. Handle `SpeechFailure.unavailable` as well, and hide the button then. |
| Hiding the button on every failure | Only `unavailable` means that this device cannot do it. After `interrupted` the next try may work, so offer it. |
| Waiting for `onDone` after `cancel` | Nothing follows a cancel. Reset the state where you call it. |
| Leaving `endOnSilence` on for a held button | A silence closes the microphone while the person still holds it. Set it to `false`. |
| Counting on `task`, `otherAudio`, `bluetooth` or `haptics` on Android, or `maskOffensiveWords` on iOS and macOS | The platform ignores them. See [Options](#options). |
| Playing a sound of the app during a listen on iOS | The listen takes the audio session: the sound is stopped and does not resume by itself. Start it again in `onDone` or `onFailure`. Other apps' audio pauses and is told when it may resume, unless `otherAudio` is `duck` or `mix`. |
| Leaving a screen without `cancel` | The microphone stays open until the listen ends, and its callbacks reach a disposed `State`. |
| Counting on a new prompt after `permissionDenied` | iOS and macOS show none, and Android stops after a second refusal. Point to the system settings. |
| Missing usage strings on iOS or macOS | The system ends the app at the first `prepare` or `listen`. Add both to `Info.plist`. |
| A sandboxed macOS app without the `com.apple.security.device.audio-input` entitlement | The sandbox keeps the microphone from the app. Add it to both entitlement files, see [Installation](../getting-started/installation.md#macos). |
| Falling back to another recogniser where this one refuses | It may send the audio to a server, which is what the refusal prevents. |

<a name="related-documentation"></a>
## Related Documentation

- [Wake Phrase](wake-phrase.md): hands-free talk after a phrase of your own.
- [Installation](../getting-started/installation.md): the usage strings, the macOS entitlement and the Android manifest entries.
- [Testing](../guides/testing.md): playing a listen and a wake in a test.
