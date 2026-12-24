# Speech

Turn speech into text on the phone itself with the `Speech` facade: check the phone, ask for the permission, listen, and handle the one way each listen ends.

- [Basic Usage](#basic-usage)
- [Quick Reference](#quick-reference)
- [Support](#support)
- [Permission](#permission)
- [Listening](#listening)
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

`Speech` is a static facade over the recogniser of the phone, held to the device. The `Future` of `listen` completes when the microphone is open or the listen was refused, not when the person has finished speaking: the callbacks report that.

<a name="quick-reference"></a>
## Quick Reference

| Member | Returns | Meaning |
|:-------|:--------|:--------|
| `Speech.isSupported(localeId)` | `Future<bool>` | Whether the device itself recognises the locale. |
| `Speech.hasPermission()` | `Future<bool>` | Whether the permission is there already. |
| `Speech.prepare()` | `Future<SpeechPermission>` | Asks for the permission the first time. |
| `Speech.listen({localeId, onWords, onFailure, onDone, listenFor, pauseFor})` | `Future<void>` | Opens the microphone. |
| `Speech.stop()` | `Future<void>` | Closes the microphone and lets the final words arrive. |
| `Speech.cancel()` | `Future<void>` | Closes the microphone and throws away what was heard. |
| `Speech.fake({supported, permission, granted})`, `Speech.unfake()` | `FakeSpeech`, `void` | Replaces the phone in a test, and puts it back. |

<a name="support"></a>
## Support

`isSupported` asks no permission, so call it when the screen opens and show the microphone button only when it answers `true`. `localeId` is a language and a region, `en_US` or `tr_TR`.

| Platform | What it answers |
|:---------|:----------------|
| iOS | Whether the phone recognises this language on the device. The region is not compared |
| Android 13 and later | Whether the phone has an on-device recogniser and this language is installed for this region |
| Android 12 | Whether the phone has an on-device recogniser at all, whatever the locale |
| Android 11 and older | `false` |
| Web, macOS, Windows, Linux, tvOS | `false` |

Android has the languages as separate downloads. On Android 12, and where the recogniser does not list its languages, a phone that has the recogniser but not the language answers `true` here, and only the listen finds out. It fails with `SpeechFailure.unavailable`, so hide the button then; `isSupported` keeps answering `true`. A recogniser that does not name the language as the reason makes it `SpeechFailure.interrupted` instead, on every try: when a retry fails the same way, say that the language may be missing on the phone.

<a name="permission"></a>
## Permission

`prepare` asks for the microphone, and on iOS for speech recognition as well. Once the person has allowed it, `prepare` answers without a prompt. After a refusal iOS never asks again, and Android asks once more.

| `SpeechPermission` | Meaning |
|:-------------------|:--------|
| `granted` | The phone is ready to listen. |
| `denied` | The microphone or speech recognition is refused. The person can change it in the system settings. |
| `unavailable` | There is nothing to allow or refuse: no recogniser, an iOS restriction (Screen Time, a managed device) on speech recognition, or a platform other than Android and iOS. |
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
| `listenFor` | The longest the microphone stays open. Default 60 seconds. |
| `pauseFor` | How long a silence closes the microphone, the silence before the first word included. Default 4 seconds. |

The phone may close the microphone sooner than either duration. `stop` closes it at once: the final words and then `onDone` arrive within two and a half seconds.

A listen does not go on behind another app: leaving the app ends it on both platforms. On iOS a phone call, and a headset that is plugged in or removed, end it too. The words so far are the final ones then.

<a name="how-a-listen-ends"></a>
## How a Listen Ends

Every listen ends exactly once, in one of these ways:

| What happened | Callback |
|:--------------|:---------|
| The microphone closed after some words: `stop`, a silence, `listenFor`, leaving the app | `onWords` with `isFinal` true, then `onDone` |
| `stop` was called and nothing had been heard | `onDone` |
| The microphone closed by itself and nothing had been heard | `onFailure(SpeechFailure.nothingHeard)` |
| The microphone or speech recognition is refused | `onFailure(SpeechFailure.permissionDenied)` |
| This phone cannot recognise the locale on the device, or a restriction rules speech recognition out | `onFailure(SpeechFailure.unavailable)` |
| The listen could not start this time or broke off: a busy recogniser or microphone, an audio error, a prompt Android cancelled, the app left before the microphone opened | `onFailure(SpeechFailure.interrupted)` |
| `cancel` was called | None |
| Another `listen` was called | None for the first one; the second starts |

What the phone reports late about an ended listen is dropped, so it never reaches the next one. A second `listen` right after `stop` drops the last words of the first; wait for its `onDone` to keep them.

Hide the microphone button when `isSupported` is false or a listen fails with `unavailable`: a retry cannot help there. On `interrupted` keep the button and offer a retry. It is also the answer when the phone does not say what went wrong.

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

The audio does not leave the phone. There is no option for a network recogniser: where the device cannot do it, the listen fails and no microphone opens. What stands behind that differs per platform:

| Platform | What the package does | Who guarantees it |
|:---------|:----------------------|:------------------|
| iOS | Listens only with a recogniser that reports `supportsOnDeviceRecognition` for this language, and sets `requiresOnDeviceRecognition` on the request | iOS, which must not send the audio of such a request over the network |
| Android 12 and later | Uses only the recogniser of `SpeechRecognizer.createOnDeviceSpeechRecognizer`, and asks it to stay offline with `EXTRA_PREFER_OFFLINE` | The on-device recogniser itself. It comes with the phone, and the package cannot look inside it |

This package logs no words, no audio and no locale.

<a name="gotchas"></a>
## Gotchas

| Mistake | Fix |
|:--------|:----|
| Appending `words` to the field on every `onWords` | It is everything heard so far. Write it after the text that was there before the listen. |
| Reading `isSupported` as "this language works" on Android 12 | It speaks for the phone there. Handle `SpeechFailure.unavailable` as well, and hide the button then. |
| Hiding the button on every failure | Only `unavailable` means that this phone cannot do it. After `interrupted` the next try may work, so offer it. |
| Waiting for `onDone` after `cancel` | Nothing follows a cancel. Reset the state where you call it. |
| Playing a sound of the app during a listen on iOS | The listen takes the audio session: the sound is stopped and does not resume by itself. Start it again in `onDone` or `onFailure`. Other apps' audio pauses and is told when it may resume. |
| Leaving a screen without `cancel` | The microphone stays open until the listen ends, and its callbacks reach a disposed `State`. |
| Counting on a new prompt after `permissionDenied` | iOS shows none, and Android stops after a second refusal. Point to the system settings. |
| Missing usage strings on iOS | iOS ends the app at the first `prepare` or `listen`. Add both to `Info.plist`. |
| Falling back to another recogniser where this one refuses | It may send the audio to a server, which is what the refusal prevents. |

<a name="related-documentation"></a>
## Related Documentation

- [Installation](../getting-started/installation.md): the usage strings and the manifest entries.
- [Testing](../guides/testing.md): playing a listen in a test.
