# Testing

Test code that dictates or waits for a phrase without a device, a microphone or a mocking library: `Speech.fake` answers the checks, and the test plays the words.

- [Playing a Listen](#playing-a-listen)
- [Playing a Wake](#playing-a-wake)
- [What the Phone Answers](#what-the-phone-answers)
- [Assertions](#assertions)
- [Resetting the Static](#resetting-the-static)
- [Related Documentation](#related-documentation)

<a name="playing-a-listen"></a>
## Playing a Listen

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';

void main() {
  tearDown(Speech.unfake);

  test('the words land in the note', () async {
    final FakeSpeech speech = Speech.fake();
    String note = '';
    bool closed = false;

    await Speech.listen(
      localeId: 'en_US',
      onWords: (String words, bool isFinal) => note = words,
      onFailure: (SpeechFailure failure) => fail(failure.name),
      onDone: () => closed = true,
    );

    speech.hear('hello');
    speech.hear('hello there', isFinal: true);

    expect(note, 'hello there');
    expect(closed, isTrue);
    speech.assertListened('en_US');
  });
}
```

| Member | What it plays |
|:-------|:--------------|
| `hear(words)` | Words heard so far: `onWords(words, false)`. Empty words, or the same ones again, are silence and call nothing. |
| `hear(words, isFinal: true)` | The final words: `onWords(words, true)`, then `onDone`. |
| `level(level)` | The loudness, from 0 to 1: `onLevel(level)`. |
| `finish()` | The microphone closing: the last words once more as the final ones, then `onDone`. Without any words it is `onFailure(SpeechFailure.nothingHeard)`, or `onDone` when the app called `Speech.stop`. |
| `fail(failure)` | `onFailure(failure)`. After `Speech.stop` the same as `finish()`. |

`onOpen` runs inside `listen` itself. Nothing else happens on its own: a fake listen has no timers, so `listenFor` and `pauseFor` do not end it, and after `Speech.stop()` it stays open until the test plays its last words or calls `finish`. Each member throws a `StateError` when no listen is running, for example after a cancel or after the final words.

<a name="playing-a-wake"></a>
## Playing a Wake

A fake wake runs the rules of the real one, its timers and the app's lifecycle included, so test it in `testWidgets` and move time with `pump`.

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';

void main() {
  tearDown(Speech.unfake);

  testWidgets('the command after the phrase is asked', (tester) async {
    final FakeSpeech speech = Speech.fake();
    final List<String> asked = <String>[];

    final WakeListen wake = await Speech.wake(
      phrases: <String>['Hey Nova'],
      localeId: 'en_US',
      onWake: (match) {},
      onCommand: (command) => asked.add(command.words),
      onFailure: (failure) => fail(failure.name),
    );

    speech.hearWake('Hey Nova');
    speech.hearWake('Hey Nova lights off', isFinal: true);
    expect(asked, <String>['lights off']);

    // The phrase alone hands over empty words once `commandWithin` passed.
    speech.hearWake('Hey Nova', isFinal: true);
    await tester.pump(const Duration(seconds: 4));
    expect(asked, <String>['lights off', '']);

    speech.assertWakeListened('Hey Nova');
    await wake.stop();
  });
}
```

`hearWake(words, {closes, isFinal})` plays the text of the phrase being spoken, the wake phrase included. `closes` says that the device will not revise it any more, which decides whether it was the phrase; `isFinal` says that the silence after it was heard too. The next call then starts anew. It throws a `StateError` while no wake has its microphone open: after a `listen` ended, `pump` first.

<a name="what-the-phone-answers"></a>
## What the Phone Answers

`Speech.fake` takes the answers, and `supported`, `wakeSupported` and `permission` can be changed later on the returned `FakeSpeech`.

| Argument | Default | Answers |
|:---------|:--------|:--------|
| `supported` | `true` | `Speech.isSupported`. While it is `false`, a listen fails with `unavailable`. |
| `wakeSupported` | `true` | `Speech.isWakeSupported`, whatever `supported` says. While it is `false`, a wake fails with `unavailable`. |
| `permission` | `SpeechPermission.granted` | `Speech.prepare`. While it is `denied`, `unavailable` or `interrupted`, a listen and a wake fail accordingly. |
| `granted` | Follows `permission` | `Speech.hasPermission` before the first `prepare`, `listen` or `wake`. |

Pass `granted: false` for a person who has not been asked yet:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';

void main() {
  tearDown(Speech.unfake);

  test('the first tap asks for the permission', () async {
    final FakeSpeech speech = Speech.fake(granted: false);

    expect(await Speech.hasPermission(), isFalse);
    expect(await Speech.prepare(), SpeechPermission.granted);
    expect(await Speech.hasPermission(), isTrue);
    speech.assertPrepared();
  });
}
```

<a name="assertions"></a>
## Assertions

Each assertion throws an `AssertionError` that says what happened instead.

| Assertion | Passes when |
|:----------|:------------|
| `assertPrepared()` | The app called `Speech.prepare`. The permission check inside a listen or a wake does not count. |
| `assertListened(localeId)` | The app listened in this locale, a refused listen included. |
| `assertNothingListened()` | The app never called `Speech.listen`. |
| `assertWakeListened(phrase)` | The app waited for this phrase with `Speech.wake`, a refused wake included. |
| `assertStopped()` | The app called `Speech.stop`. |
| `assertCancelled()` | The app called `Speech.cancel`. |

The records behind them are `prepareCount`, `listenedLocales`, `wakeRequests`, `stopCount` and `cancelCount`. `listenedOptions` holds the options of every listen, resolved against `Speech.defaults` and the built-in values, and each entry of `wakeRequests` has its `phrases`, `localeId`, `options` and `speech`. `isListening` tells whether a listen is still open.

<a name="resetting-the-static"></a>
## Resetting the Static

The fake is a static and stays until `Speech.unfake()`, so call that in `tearDown`, as the samples above do. In a Magic app, `Magic.flush()` does not remove it. `Speech.defaults` is a static too and `fake` and `unfake` leave it as it is: a test that sets it puts `const SpeechOptions()` back.

Install the fake before the code under test runs. Without it `Speech` calls the package's platform channel, which nothing answers in a test, and in a `testWidgets` body such a call may never complete.

<a name="related-documentation"></a>
## Related Documentation

- [Speech](../basics/speech.md): the facade under test, and how a listen ends.
- [Wake Phrase](../basics/wake-phrase.md): the callbacks and states of a wake.
- [Installation](../getting-started/installation.md): setting the package up.
