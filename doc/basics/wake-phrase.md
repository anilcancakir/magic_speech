# Wake Phrase

Wait for a phrase of your own with `Speech.wake` while the app is on screen, and get the command the person says after it, recognised on the device.

- [Basic Usage](#basic-usage)
- [Quick Reference](#quick-reference)
- [Support](#support)
- [Phrases](#phrases)
- [A Call](#a-call)
- [Options](#options)
- [States](#states)
- [Pausing](#pausing)
- [Failures](#failures)
- [Privacy](#privacy)
- [Gotchas](#gotchas)
- [Related Documentation](#related-documentation)

<a name="basic-usage"></a>
## Basic Usage

```dart
import 'package:magic_speech/magic_speech.dart';

Future<WakeListen?> startWake(void Function(String command) ask) async {
  if (!await Speech.isWakeSupported('en_US')) return null;

  return Speech.wake(
    phrases: <String>['Hey Nova'],
    localeId: 'en_US',
    onWake: (match) => print('Heard ${match.phrase}.'),
    onCommand: (command) => ask(command.words),
    onDismiss: () => print('It was not the phrase.'),
    onFailure: (failure) => print(failure.name),
  );
}
```

`Speech.wake` completes once the microphone is open or the attempt failed; a failed one has `onFailure` run and its state is `ended`. It asks for the permission as a listen does, and needs the same [setup](../getting-started/installation.md). It listens only while the app is on screen: not in the background, not behind the lock screen and not with the app closed. Stop it when the screen that uses it goes away.

<a name="quick-reference"></a>
## Quick Reference

| Member | Returns | Meaning |
|:-------|:--------|:--------|
| `Speech.isWakeSupported(localeId)` | `Future<bool>` | Whether the device can wait for a phrase in this locale. Asks for no permission. |
| `Speech.wake({phrases, localeId, onWake, onCommand, onFailure, onWords, onDismiss, onLevel, options, speech})` | `Future<WakeListen>` | Starts waiting. |
| `WakeListen.state` | `ValueListenable<WakeState>` | Where the wake stands. |
| `WakeListen.pause()`, `WakeListen.resume()` | `Future<void>` | Closes the microphone, and opens it again. |
| `WakeListen.stop()` | `Future<void>` | Ends the wake. No callback follows. |

| Callback | When it runs |
|:---------|:-------------|
| `onWake(match)` | A phrase was heard, before it is certain. `match.phrase` is the entry of `phrases`, `match.heard` what the device wrote. |
| `onWords(words)` | The command so far, each time it changed. Optional. |
| `onCommand(command)` | The whole command, after the silence that ends it. `command.words` is empty when the phrase stood alone. |
| `onDismiss()` | Instead of `onCommand`, when it was not the phrase after all. Optional. |
| `onFailure(failure)` | The wake ended by itself. At most once. |
| `onLevel(level)` | How loud the microphone is, from 0 to 1. Optional. |

<a name="support"></a>
## Support

Call `isWakeSupported` before you offer the wake. A device may support a listen and no wake.

| Platform | Wake |
|:---------|:-----|
| iOS 15.0 and later, macOS 12.0 and later | Where the device recognises the language itself, as `isSupported` answers |
| Android 13 and later | Where the phone has a microphone and an on-device recogniser with the language installed for the region |
| Android 12 and older | `false` |
| Web, Windows, Linux, tvOS | `false` |

On Android the person installs a language in the system settings or in the system's own download dialog; the package downloads none. A phone too busy to name its languages within two seconds answers `true`, and the wake fails with `unavailable` if the language is missing. A recogniser that never reads the audio it is given makes the wake fail with `unavailable`, and `isWakeSupported` answers `false` until the app restarts.

<a name="phrases"></a>
## Phrases

Use an opener and a name of two or more syllables, such as "Hey Nova". The phrase and its command are told apart by the spaces between words, so a language written without them, such as Japanese or Chinese, brings no command. The last word of a phrase is its name, the words before it are its opener. The case of the letters does not matter, a longer form of the name counts, and an opener `hey` is also taken as it is often written (`hay`, `ey`, `he`, `hei`). Of several phrases that fit, the first in the list wins. An empty list, or a phrase or alias without a letter or digit, throws an `ArgumentError`.

A phrase that the recogniser writes as one word (`heynova`) is taken as well, so it needs no alias. An alias is for another spelling of a phrase. While testing, show `match.heard` of the calls that light to see which spellings the device writes:

```dart
import 'package:magic_speech/magic_speech.dart';

const WakeOptions options = WakeOptions(
  aliases: <String, List<String>>{
    'Hey Kalem': <String>['Hey Kelem'],
  },
);
```

The phrases and their aliases go to the recogniser as hints, ahead of `SpeechOptions.hints`.

<a name="a-call"></a>
## A Call

A call runs from the phrase to its command:

1. `onWake` comes at once, on a partial text, and the state turns `woken`.
2. `onWords` brings the command as it grows.
3. A silence ends it and `onCommand` hands it over. After the phrase alone the wake waits `commandWithin` for a word, and `commandFor` ends a call that lasts too long.
4. When the closing text shows that it was not the phrase, `onDismiss` runs instead of `onCommand`.

So show a light on `onWake`, and act only on `onCommand`. A call is recognised best after a short pause; in the middle of unbroken talk, or in loud noise, it may be missed. When the device writes the phrase another way there, add that spelling as an [alias](#phrases).

The recogniser may also take the phrase out of its partial texts and write it again in the closing one. Such a call is dismissed, then wakes once more and hands over what was said up to the next short pause, whatever `silence` and `commandFor` say.

The phrase said once more after the phrase alone is not part of the command: "Hey Nova", a pause, "Hey Nova, lights off" brings "lights off". The name alone is no command either, because a recogniser may write it twice: "Hey Nova Nova" waits on for the command. A phrase of one word stays, since it may be the first word of the command.

A call that is cut off by `pause`, by a `listen`, by leaving the app or by a microphone that closed gets neither `onCommand` nor `onDismiss`. Follow `state`, which leaves `woken` in every case.

<a name="options"></a>
## Options

`WakeOptions`, honoured on every platform that supports a wake:

| Field | Built in | Meaning |
|:------|:---------|:--------|
| `silence` | 700 milliseconds | The silence after the last word that ends the command. The device measures it; in a noisy room or with a very soft voice it takes about twice as long |
| `commandWithin` | 4 seconds | How long the wake waits for a command after the phrase alone |
| `commandFor` | 20 seconds | The longest a call lasts, from the moment the phrase was heard. The words so far are the command then |
| `eager` | `true` | The first letters of the name, at least three, are enough to wake. It wakes sooner and is dismissed more often. No effect on a phrase of one word |
| `strict` | `false` | Whether the closing text has to hold the whole phrase, opener included. `false` lets the name confirm it without its opener, as long as no longer word stands before the name |
| `aliases` | none | Other whole spellings of a phrase, keyed by the phrase as it is in `phrases` |

`speech` takes the [`SpeechOptions`](speech.md#options) of the microphone and the recogniser, and wins over `Speech.defaults` field by field. `listenFor`, `pauseFor` and `endOnSilence` have no meaning for a wake; the others apply on the platforms listed there.

```dart
import 'package:magic_speech/magic_speech.dart';

Future<WakeListen> startQuietly() {
  return Speech.wake(
    phrases: <String>['Hey Nova'],
    localeId: 'en_US',
    options: const WakeOptions(silence: Duration(seconds: 1), eager: false),
    speech: const SpeechOptions(otherAudio: OtherAudio.mix),
    onWake: (match) {},
    onCommand: (command) => print(command.words),
    onFailure: (failure) => print(failure.name),
  );
}
```

<a name="states"></a>
## States

| `WakeState` | Meaning |
|:------------|:--------|
| `opening` | The microphone is being opened, again after it closed by itself too |
| `waiting` | The microphone is open and no phrase was heard |
| `woken` | A phrase was heard and the command after it is awaited |
| `paused` | The microphone is closed until the app, a `listen` that ends or the person coming back opens it again |
| `ended` | The microphone is closed for good |

The listeners of `state` run before the callback that belongs to the change.

```dart
import 'package:flutter/widgets.dart';
import 'package:magic_speech/magic_speech.dart';

Widget wakeLight(WakeListen wake) {
  return ValueListenableBuilder<WakeState>(
    valueListenable: wake.state,
    builder: (context, state, _) => Text(state.name),
  );
}
```

<a name="pausing"></a>
## Pausing

There is one microphone, so a `Speech.listen` pauses the wake and gives it back when it ended. `Speech.stop` and `Speech.cancel` are about the listen only. A second `Speech.wake` ends the first without a callback. A wake that is started while a `listen` runs, or while the app is not on screen, completes paused and opens after that.

Leaving the app pauses the wake and coming back resumes it, unless the app had paused it itself. An app that only lost the focus, or shows a system prompt, keeps waiting. On macOS an app is also away while other windows cover all of it, or while another Space is in front.

An app that speaks its own answer pauses the wake meanwhile, or it may hear itself:

```dart
import 'package:magic_speech/magic_speech.dart';

Future<void> answerAloud(WakeListen wake, Future<void> Function() speak) async {
  await wake.pause();
  try {
    await speak();
  } finally {
    await wake.resume();
  }
}
```

`pause` drops a call under way. The wake stays paused until `resume`, also when the person leaves and comes back.

<a name="failures"></a>
## Failures

A microphone that closes for a passing reason, a phone call for one, opens again: the state is `opening`, and the wake tries after a second, then less often, at least every eight seconds. The wake ends with `onFailure` when it cannot go on:

| `SpeechFailure` | When | What to do |
|:----------------|:-----|:-----------|
| `permissionDenied` | The microphone or speech recognition is refused | Point to the system settings |
| `unavailable` | This device cannot wait for the phrase, or a restriction rules speech recognition out | Hide the feature |
| `interrupted` | The attempt that `Speech.wake` waits for failed, or the recogniser broke. A wake that completed paused keeps trying instead | Offer to start it again with `Speech.wake` |

A wake never fails with `nothingHeard`: waiting in silence is what it does. `pause`, `resume` and `stop` may be called in any state and more than once.

<a name="privacy"></a>
## Privacy

While a wake waits the microphone stays open: iOS and Android show their microphone indicator, and on iOS other apps' audio pauses unless `otherAudio` is `duck` or `mix`. The audio does not leave the device, and there is no network fallback: what stands behind that is the same as for a [listen](speech.md#privacy).

What the person says while a wake waits is recognised on the device, and only the texts of the open phrase go from the native half to Dart. The app hears of nothing but the phrase and its command; `match.heard` is the whole text of the phrase that lit, which may hold words before it. The package logs no words.

<a name="gotchas"></a>
## Gotchas

| Mistake | Fix |
|:--------|:----|
| Acting on `onWake` | It runs before the phrase is certain. Show a light there and act only on `onCommand`. |
| Waiting for `onCommand` or `onDismiss` to reset the screen | A call that is cut off gets neither. Follow `state`. |
| Speaking an answer while the wake waits | The wake hears it. Await `pause`, speak, then `resume`. |
| Reading `isSupported` as "a wake works here" | Ask `isWakeSupported`: Android needs version 13 and the language installed. |
| A short phrase of one word | It lights in the middle of any sentence. Use an opener and a name of two or more syllables. |
| Leaving a screen without `stop` | The wake keeps the microphone and calls back into the closed screen. A screen that goes away while `Speech.wake` is still opening stops it as soon as the call returns. |
| Ending a wake with `Speech.cancel` | It is about the listen only. Call `stop` on the `WakeListen`. |
| Expecting a wake in the background | It listens only while the app is on screen. |
| Keeping other apps' music playing on iOS | The default `otherAudio` pauses it. Pass `speech: SpeechOptions(otherAudio: OtherAudio.mix)`. |

<a name="related-documentation"></a>
## Related Documentation

- [Speech](speech.md): listening, the options and privacy.
- [Installation](../getting-started/installation.md): the usage strings and the macOS entitlement.
- [Testing](../guides/testing.md): playing a wake in a test.
