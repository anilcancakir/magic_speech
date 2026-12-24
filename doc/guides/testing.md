# Testing

Test code that dictates without a phone, a microphone or a mocking library: `Speech.fake` answers the checks, and the test plays the words.

- [Playing a Listen](#playing-a-listen)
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
| `finish()` | The microphone closing: the last words once more as the final ones, then `onDone`. Without any words it is `onFailure(SpeechFailure.nothingHeard)`, or `onDone` when the app called `Speech.stop`. |
| `fail(failure)` | `onFailure(failure)`. After `Speech.stop` the same as `finish()`. |

Nothing happens on its own: the fake has no timers, so `listenFor` and `pauseFor` do not end a listen, and after `Speech.stop()` the listen stays open until the test plays its last words or calls `finish`. Each member throws a `StateError` when no listen is running, for example after a cancel or after the final words.

<a name="what-the-phone-answers"></a>
## What the Phone Answers

`Speech.fake` takes the answers, and `supported` and `permission` can be changed later on the returned `FakeSpeech`.

| Argument | Default | Answers |
|:---------|:--------|:--------|
| `supported` | `true` | `Speech.isSupported`. While it is `false`, a listen fails with `unavailable`. |
| `permission` | `SpeechPermission.granted` | `Speech.prepare`. While it is `denied`, `unavailable` or `interrupted`, a listen fails accordingly. |
| `granted` | Follows `permission` | `Speech.hasPermission` before the first `prepare` or `listen`. |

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
| `assertPrepared()` | The app called `Speech.prepare`. The permission check inside a listen does not count. |
| `assertListened(localeId)` | The app listened in this locale, a refused listen included. |
| `assertNothingListened()` | The app never called `Speech.listen`. |
| `assertStopped()` | The app called `Speech.stop`. |
| `assertCancelled()` | The app called `Speech.cancel`. |

The records behind them are `prepareCount`, `listenedLocales`, `stopCount` and `cancelCount`. `isListening` tells whether a listen is still open.

<a name="resetting-the-static"></a>
## Resetting the Static

The fake is a static and stays until `Speech.unfake()`, so call that in `tearDown`, as the samples above do. In a Magic app, `Magic.flush()` does not remove it.

Install the fake before the code under test runs. Without it `Speech` calls the package's platform channel, which nothing answers in a test, and in a `testWidgets` body such a call may never complete.

<a name="related-documentation"></a>
## Related Documentation

- [Speech](../basics/speech.md): the facade under test, and how a listen ends.
- [Installation](../getting-started/installation.md): setting the package up.
