import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';
import 'package:magic_speech/src/recognisers/device_recogniser.dart';
import 'package:magic_speech/src/wake/wake_handlers.dart';

import '../support/fake_speech_platform.dart';

/// The rules of a wake, driven through the channel as the phone drives them.
void main() {
  final TestWidgetsFlutterBinding binding =
      TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSpeechPlatform phone;
  late DeviceRecogniser recogniser;
  late List<String> heard;
  late List<WakeListen> started;

  Future<WakeListen> wake({
    String name = '',
    List<String> phrases = const <String>['Hey Kalem'],
    WakeOptions options = const WakeOptions(),
    void Function(WakeMatch match)? onWake,
    void Function(String words)? onWords,
    void Function(WakeCommand command)? onCommand,
    void Function()? onDismiss,
    void Function(double level)? onLevel,
    void Function(SpeechFailure failure)? onFailure,
  }) async {
    final WakeListen listening = await recogniser.wake(
      request: WakeRequest(
        phrases: phrases,
        localeId: 'tr_TR',
        options: options,
        speech: SpeechOptions.builtIn,
      ),
      handlers: WakeHandlers(
        onWake:
            onWake ??
            (WakeMatch match) =>
                heard.add('${name}wake ${match.phrase} (${match.heard})'),
        onWords: onWords ?? (String words) => heard.add('${name}words $words'),
        onCommand:
            onCommand ??
            (WakeCommand command) =>
                heard.add('${name}command ${command.phrase}: ${command.words}'),
        onDismiss: onDismiss ?? () => heard.add('${name}dismiss'),
        onLevel: onLevel,
        onFailure:
            onFailure ??
            (SpeechFailure failure) => heard.add('$name${failure.name}'),
      ),
    );
    started.add(listening);

    return listening;
  }

  Future<void> listen({
    void Function()? onDone,
    void Function(SpeechFailure failure)? onFailure,
  }) {
    return recogniser.listen(
      localeId: 'tr_TR',
      options: SpeechOptions.builtIn,
      onWords: (String words, bool isFinal) => heard.add('listen $words'),
      onDone: onDone ?? () => heard.add('listen done'),
      onFailure:
          onFailure ??
          (SpeechFailure failure) => heard.add('listen ${failure.name}'),
    );
  }

  Future<void> appBecomes(AppLifecycleState state) async {
    await binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
      null,
    );
  }

  /// Lets the phone answer the calls that wait for one another.
  Future<void> phoneAnswers(WidgetTester tester) async {
    for (int answer = 0; answer < 5; answer++) {
      await tester.pump();
    }
  }

  /// Runs [body] and answers what the app threw into its zone.
  Future<List<Object>> errorsOf(Future<void> Function() body) async {
    final List<Object> errors = <Object>[];
    await runZonedGuarded(body, (Object error, _) => errors.add(error));

    return errors;
  }

  /// Runs [body] in fake time. Whatever it did, two microphones were never
  /// open at once, and nothing follows the stop of its wakes.
  void testWake(String description, Future<void> Function(WidgetTester) body) {
    testWidgets(description, (WidgetTester tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      phone = FakeSpeechPlatform(binding.defaultBinaryMessenger);
      recogniser = DeviceRecogniser();
      heard = <String>[];
      started = <WakeListen>[];

      try {
        await body(tester);
        expect(phone.overlapped, isFalse);

        await recogniser.cancel();
        for (final WakeListen listening in started) {
          await listening.stop();
        }
        final List<String> atTheEnd = List<String>.of(heard);
        await tester.pump(const Duration(minutes: 2));
        expect(heard, atTheEnd);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        await appBecomes(AppLifecycleState.resumed);
        phone.remove();
      }
    });
  }

  group('the state', () {
    testWake('goes through each of its values', (WidgetTester tester) async {
      final WakeListen listening = await wake();
      final List<WakeState> states = <WakeState>[listening.state.value];
      listening.state.addListener(() => states.add(listening.state.value));

      await phone.phrase('Hey Kalem');
      await phone.phrase('Hey Kalem sil', isFinal: true);
      await listening.pause();
      await listening.resume();
      await listening.stop();

      expect(states, <WakeState>[
        WakeState.waiting,
        WakeState.woken,
        WakeState.waiting,
        WakeState.paused,
        WakeState.opening,
        WakeState.waiting,
        WakeState.ended,
      ]);
    });

    testWake('is waiting only once the phone answered', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listening.pause();
      phone.gates['wake'] = Completer<void>();
      final Future<void> resuming = listening.resume();
      await tester.pump();
      expect(phone.wakes, hasLength(2));
      expect(listening.state.value, WakeState.opening);

      phone.gates['wake']!.complete();
      await resuming;
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('is ended after a first attempt that failed', (_) async {
      phone.broken = 'wake';

      final WakeListen listening = await wake();

      expect(listening.state.value, WakeState.ended);
      expect(heard, <String>['interrupted']);
    });
  });

  group('a call', () {
    testWake('in one breath hands its command over when the round ends', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await phone.phrase('Hey');
      expect(heard, isEmpty);

      await phone.phrase('Hey kal');
      await tester.pump();
      expect(heard, <String>['wake Hey Kalem (Hey kal)']);
      expect(listening.state.value, WakeState.woken);
      expect(phone.wakeCommands, <bool>[true]);
      expect(phone.calls.last.arguments, <String, Object?>{
        'id': phone.lastWakeId,
        'on': true,
      });

      await phone.phrase('Hey Kalem ışıkları');
      await phone.phrase('Hey Kalem ışıkları');
      await phone.phrase('Hey Kalem ışıkları kapat', closes: true);
      expect(heard.last, 'words ışıkları kapat');

      await phone.phrase('Hey Kalem ışıkları kapat', isFinal: true);
      await tester.pump();
      expect(heard.sublist(1), <String>[
        'words ışıkları',
        'words ışıkları kapat',
        'command Hey Kalem: ışıkları kapat',
      ]);
      expect(phone.wakeCommands, <bool>[true, false]);
      expect(listening.state.value, WakeState.waiting);

      // The next one starts anew.
      await phone.phrase('Hey Kalem sil', round: 2, isFinal: true);
      expect(heard.sublist(4), <String>[
        'wake Hey Kalem (Hey Kalem sil)',
        'words sil',
        'command Hey Kalem: sil',
      ]);
    });

    testWake('takes the command after a pause', (WidgetTester tester) async {
      await wake();
      await phone.phrase('Hey Kalem');
      await phone.phrase('Hey Kalem', isFinal: true);
      await tester.pump(const Duration(milliseconds: 3900));
      await phone.phrase('ışıkları', round: 2);

      // From the first word on only the end of the round counts.
      await tester.pump(const Duration(seconds: 5));
      expect(heard.last, 'words ışıkları');

      await phone.phrase('ışıkları kapat', round: 2, isFinal: true);
      expect(heard.last, 'command Hey Kalem: ışıkları kapat');
      await tester.pump();
      expect(phone.methods, isNot(contains('wakeFinish')));
    });

    testWake('without a command hands empty words over', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await phone.phrase('Hey Kalem', isFinal: true);
      await phone.phrase('', round: 2, isFinal: true);
      await tester.pump(const Duration(milliseconds: 3999));
      expect(heard, hasLength(1));

      await tester.pump(const Duration(milliseconds: 1));
      expect(heard.last, 'command Hey Kalem: ');
      expect(listening.state.value, WakeState.waiting);
      expect(phone.wakeCommands, <bool>[true, false]);
      expect(phone.methods, isNot(contains('wakeFinish')));
    });

    testWake('waits for the command when the name is written twice', (_) async {
      await wake();
      await phone.phrase('Hey Kalem');
      await phone.phrase('Hey Kalem kalem', isFinal: true);
      expect(heard, <String>['wake Hey Kalem (Hey Kalem)']);

      await phone.phrase('ne haber', round: 2, isFinal: true);
      expect(heard.last, 'command Hey Kalem: ne haber');
    });

    // Noise may keep the round open. Its text would otherwise wake once more.
    testWake('without a command in an open round does not wake twice', (
      WidgetTester tester,
    ) async {
      await wake();
      await phone.phrase('Hey Kalem', closes: true);
      await tester.pump(const Duration(seconds: 4));
      expect(heard.last, 'command Hey Kalem: ');
      expect(phone.methods, contains('wakeFinish'));

      await phone.phrase('Hey Kalem', isFinal: true);
      expect(heard, hasLength(2));

      await phone.phrase('Hey Kalem sil', round: 2, isFinal: true);
      expect(heard.last, 'command Hey Kalem: sil');
    });

    testWake('is cut by commandFor and takes the final text', (
      WidgetTester tester,
    ) async {
      await wake();
      await phone.phrase('Hey Kalem bir');
      await tester.pump(const Duration(milliseconds: 19999));
      expect(phone.methods, isNot(contains('wakeFinish')));

      await tester.pump(const Duration(milliseconds: 1));
      expect(phone.calls.last.method, 'wakeFinish');
      expect(phone.calls.last.arguments, <String, Object?>{
        'id': phone.lastWakeId,
      });
      expect(heard.last, 'words bir');

      await phone.phrase('Hey Kalem bir iki', isFinal: true);
      expect(heard.last, 'command Hey Kalem: bir iki');
      await tester.pump(const Duration(seconds: 3));
      expect(heard.where((String line) => line.startsWith('command')), <String>[
        'command Hey Kalem: bir iki',
      ]);
    });

    testWake('cut by commandFor keeps what is there without a final text', (
      WidgetTester tester,
    ) async {
      await wake();
      await phone.phrase('Hey Kalem bir');
      await tester.pump(const Duration(seconds: 20));
      await tester.pump(const Duration(milliseconds: 2499));
      expect(heard.last, 'words bir');

      await tester.pump(const Duration(milliseconds: 1));
      expect(heard.last, 'command Hey Kalem: bir');

      await phone.phrase('Hey Kalem bir iki', isFinal: true);
      expect(heard.last, 'command Hey Kalem: bir');
    });

    testWake('cut by commandFor is judged as closed without a final text', (
      WidgetTester tester,
    ) async {
      await wake(options: const WakeOptions(strict: true));
      await phone.phrase('Hey kal sil');
      expect(heard.last, 'words sil');

      await tester.pump(const Duration(seconds: 20));
      await tester.pump(const Duration(milliseconds: 2500));
      expect(heard.last, 'dismiss');
    });

    testWake('cut by commandFor may still be dismissed', (
      WidgetTester tester,
    ) async {
      await wake();
      await phone.phrase('Hey Kalem bir');
      await tester.pump(const Duration(seconds: 20));
      await phone.phrase('Tamam geliyorum her kalem', isFinal: true);

      expect(heard.last, 'dismiss');
    });
  });

  group('a light', () {
    testWake('that vanishes for 400 ms is dismissed', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await phone.phrase('Hey Kalem');
      await phone.phrase('Her zaman');
      await tester.pump(const Duration(milliseconds: 200));
      await phone.phrase('Her zamanki');
      await tester.pump(const Duration(milliseconds: 199));
      expect(heard, hasLength(1));

      await tester.pump(const Duration(milliseconds: 1));
      expect(heard.last, 'dismiss');
      expect(listening.state.value, WakeState.waiting);
      expect(phone.wakeCommands, <bool>[true, false]);

      await phone.phrase('Hey Kalem');
      expect(heard.last, 'wake Hey Kalem (Hey Kalem)');
      expect(listening.state.value, WakeState.woken);
    });

    testWake('that comes back in time stays', (WidgetTester tester) async {
      await wake();
      await phone.phrase('Hey Kalem');
      await phone.phrase('Her zaman');
      await tester.pump(const Duration(milliseconds: 399));
      await phone.phrase('Hey Kalem');
      await tester.pump(const Duration(seconds: 2));

      expect(heard, <String>['wake Hey Kalem (Hey Kalem)']);
    });

    // As a recogniser on a Mac wrote it.
    testWake('stays when only the opener is revised', (
      WidgetTester tester,
    ) async {
      await wake();
      await phone.phrase('Hey Kalem');
      await phone.phrase('Her kalem süt');
      await tester.pump(const Duration(seconds: 1));
      await phone.phrase('Her kalem süt ekle', isFinal: true);

      expect(heard, <String>[
        'wake Hey Kalem (Hey Kalem)',
        'words süt',
        'words süt ekle',
        'command Hey Kalem: süt ekle',
      ]);
    });

    testWake('is dismissed at once when the phrase closes without it', (
      _,
    ) async {
      final WakeListen listening = await wake();
      await phone.phrase('Hey Kalem');
      await phone.phrase('Tamam geliyorum her kalem', closes: true);

      expect(heard.last, 'dismiss');
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('has 1 s to come back in a new round', (
      WidgetTester tester,
    ) async {
      await wake();
      await phone.phrase('Hey Kalem');
      await phone.phrase('Hey', round: 2);
      await tester.pump(const Duration(milliseconds: 999));
      await phone.phrase('Hey Kalem', round: 2);
      await tester.pump(const Duration(seconds: 2));
      expect(heard, hasLength(1));

      await phone.phrase('Hey', round: 3);
      await tester.pump(const Duration(milliseconds: 999));
      expect(heard, hasLength(1));

      await tester.pump(const Duration(milliseconds: 1));
      expect(heard.last, 'dismiss');
    });

    testWake('of a new round is not held to the place of the old one', (
      _,
    ) async {
      await wake();
      await phone.phrase('Bak şimdi hey Kalem');
      await phone.phrase('Hey Kalem sil', round: 2, isFinal: true);

      expect(heard.last, 'command Hey Kalem: sil');
    });
  });

  group('a report', () {
    testWake('of an older round is ignored', (_) async {
      await wake();
      await phone.phrase('Merhaba', round: 3);
      await phone.phrase('Hey Kalem', round: 2);
      expect(heard, isEmpty);

      await phone.phrase('Hey Kalem', round: 3, isFinal: true);
      await phone.phrase('Hey Kalem sil', round: 3, isFinal: true);
      expect(heard, <String>['wake Hey Kalem (Hey Kalem)']);
    });

    testWake('with an old id is ignored', (WidgetTester tester) async {
      final List<double> levels = <double>[];
      final WakeListen listening = await wake(onLevel: levels.add);
      final int old = phone.lastWakeId;
      await listening.pause();

      Future<void> reportLate() async {
        await phone.phrase('Hey Kalem sil', id: old, isFinal: true);
        await phone.level(0.5, id: old);
        await phone.end(id: old, failure: 'interrupted');
        await tester.pump(const Duration(seconds: 2));
      }

      await reportLate();
      expect(listening.state.value, WakeState.paused);
      expect(phone.wakes, hasLength(1));

      await listening.resume();
      expect(phone.lastWakeId, greaterThan(old));
      await reportLate();
      expect(listening.state.value, WakeState.waiting);

      await wake(name: 'second ');
      await reportLate();
      expect(heard, isEmpty);
      expect(levels, isEmpty);
    });

    testWake('of the level reaches onLevel only while the wake is open', (
      _,
    ) async {
      final List<double> levels = <double>[];
      final WakeListen listening = await wake(onLevel: levels.add);
      await phone.level(0.25, id: phone.lastWakeId);
      await listening.stop();
      await phone.level(0.5, id: phone.lastWakeId);

      expect(levels, <double>[0.25]);
    });
  });

  group('WakeOptions', () {
    testWake('silence goes to the phone', (_) async {
      await wake(options: const WakeOptions(silence: Duration(seconds: 1)));

      expect(phone.wakes.single['silence'], 1000);
    });

    testWake('commandWithin is the wait for a command', (
      WidgetTester tester,
    ) async {
      await wake(
        options: const WakeOptions(commandWithin: Duration(seconds: 1)),
      );
      await phone.phrase('Hey Kalem', isFinal: true);
      await tester.pump(const Duration(seconds: 1));

      expect(heard.last, 'command Hey Kalem: ');
    });

    testWake('commandFor is the longest command', (WidgetTester tester) async {
      await wake(options: const WakeOptions(commandFor: Duration(seconds: 2)));
      await phone.phrase('Hey Kalem bir');
      await tester.pump(const Duration(seconds: 2));

      expect(phone.calls.last.method, 'wakeFinish');
    });

    testWake('eager off waits for the whole name', (_) async {
      await wake(options: const WakeOptions(eager: false));
      await phone.phrase('Hey kal');
      expect(heard, isEmpty);

      await phone.phrase('Hey Kalem');
      expect(heard, hasLength(1));
    });

    testWake('strict wants the whole phrase in the final text', (_) async {
      await wake(options: const WakeOptions(strict: true));
      await phone.phrase('Hey Kalem');
      await phone.phrase('A Kalem', isFinal: true);

      expect(heard.last, 'dismiss');
    });

    testWake('aliases wake for their phrase', (_) async {
      await wake(
        options: const WakeOptions(
          aliases: <String, List<String>>{
            'Hey Kalem': <String>['Pay Kalem'],
          },
        ),
      );
      await phone.phrase('Pay Kalem sil', isFinal: true);

      expect(phone.wakes.single['phrases'], <String>['Hey Kalem', 'Pay Kalem']);
      expect(heard.last, 'command Hey Kalem: sil');
    });
  });

  group('pause and resume', () {
    testWake('close the microphone and open it with a new id', (_) async {
      final WakeListen listening = await wake();
      final int first = phone.lastWakeId;
      await listening.pause();
      await listening.pause();
      expect(phone.calls.last.method, 'cancel');
      expect(phone.calls.last.arguments, first);
      expect(
        phone.methods.where((String method) => method == 'cancel'),
        hasLength(1),
      );

      await listening.resume();
      await listening.resume();
      expect(phone.wakes, hasLength(2));
      expect(phone.lastWakeId, greaterThan(first));
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('a second resume waits for the microphone too', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listening.pause();
      phone.gates['wake'] = Completer<void>();
      final Future<void> first = listening.resume();
      bool isDone = false;
      final Future<void> second = listening.resume().then((_) => isDone = true);
      await phoneAnswers(tester);
      expect(isDone, isFalse);

      phone.gates['wake']!.complete();
      await first;
      await second;
      expect(listening.state.value, WakeState.waiting);
      expect(phone.wakes, hasLength(2));
    });

    testWake('opens after the old microphone closed', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      phone.gates['cancel'] = Completer<void>();
      final Future<void> pausing = listening.pause();
      final Future<void> resuming = listening.resume();
      await phoneAnswers(tester);
      expect(phone.wakes, hasLength(1));

      phone.gates['cancel']!.complete();
      await pausing;
      await resuming;
      expect(phone.wakes, hasLength(2));
    });

    // An app speaks its answer once the pause is through.
    testWake('waits for the microphone also in a second pause and stop', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      phone.gates['cancel'] = Completer<void>();
      final List<String> closed = <String>[];
      final List<Future<void>> waiting = <Future<void>>[
        listening.pause().then((_) => closed.add('pause')),
        listening.pause().then((_) => closed.add('second pause')),
        listening.stop().then((_) => closed.add('stop')),
        listening.stop().then((_) => closed.add('second stop')),
      ];
      await phoneAnswers(tester);
      expect(closed, isEmpty);

      phone.gates['cancel']!.complete();
      await Future.wait(waiting);
      expect(phone.methods.where((String name) => name == 'cancel'), <String>[
        'cancel',
      ]);
    });

    testWake('a pause drops the call under way', (WidgetTester tester) async {
      final WakeListen listening = await wake();
      await phone.phrase('Hey Kalem bir');
      await listening.pause();
      await tester.pump(const Duration(seconds: 30));
      expect(heard, <String>['wake Hey Kalem (Hey Kalem bir)', 'words bir']);

      await listening.resume();
      await phone.phrase('iki', isFinal: true);
      expect(heard, hasLength(2));
    });

    testWake('a pause while the microphone opens closes it again', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listening.pause();
      phone.gates['wake'] = Completer<void>();
      final Future<void> resuming = listening.resume();
      await tester.pump();
      final Future<void> pausing = listening.pause();
      phone.gates['wake']!.complete();
      await resuming;
      await pausing;

      expect(phone.calls.last.method, 'cancel');
      expect(phone.calls.last.arguments, phone.lastWakeId);
      expect(listening.state.value, WakeState.paused);
    });

    // The phone answered once that it can. Asking again costs time.
    testWake('a resume does not ask for the support again', (_) async {
      final WakeListen listening = await wake();
      await listening.pause();
      phone.calls.clear();
      await listening.resume();

      expect(phone.methods, <String>['prepare', 'wake']);
    });
  });

  group('leaving the app', () {
    testWake('pauses the wake, and coming back resumes it', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await appBecomes(AppLifecycleState.inactive);
      expect(listening.state.value, WakeState.waiting);

      await appBecomes(AppLifecycleState.paused);
      await tester.pump();
      expect(listening.state.value, WakeState.paused);
      expect(phone.calls.last.method, 'cancel');

      await appBecomes(AppLifecycleState.resumed);
      await tester.pump();
      expect(listening.state.value, WakeState.waiting);
      expect(phone.wakes, hasLength(2));
    });

    testWake('leaves a wake the app paused itself paused', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listening.pause();
      await appBecomes(AppLifecycleState.paused);
      await appBecomes(AppLifecycleState.resumed);
      await tester.pump();
      expect(listening.state.value, WakeState.paused);
      expect(phone.wakes, hasLength(1));

      await listening.resume();
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('keeps a resume for the way back', (WidgetTester tester) async {
      final WakeListen listening = await wake();
      await listening.pause();
      await appBecomes(AppLifecycleState.paused);
      await listening.resume();
      expect(listening.state.value, WakeState.paused);

      await appBecomes(AppLifecycleState.resumed);
      await tester.pump();
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('while the first microphone opens pauses it', (
      WidgetTester tester,
    ) async {
      phone.gates['prepare'] = Completer<void>();
      final Future<WakeListen> starting = wake();
      await tester.pump();
      await appBecomes(AppLifecycleState.paused);
      final WakeListen listening = await starting;
      expect(listening.state.value, WakeState.paused);

      phone.gates['prepare']!.complete();
      await phoneAnswers(tester);
      expect(phone.wakes, isEmpty);

      await appBecomes(AppLifecycleState.resumed);
      await tester.pump();
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('ends a listen, and the wake opens only on the way back', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listen();
      await appBecomes(AppLifecycleState.paused);
      await phoneAnswers(tester);
      expect(heard, <String>['listen nothingHeard']);
      expect(phone.wakes, hasLength(1));

      await appBecomes(AppLifecycleState.resumed);
      await tester.pump();
      expect(listening.state.value, WakeState.waiting);
    });
  });

  group('a listen during a wake', () {
    testWake('opens after the wake let go of the microphone', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      phone.gates['cancel'] = Completer<void>();
      final Future<void> starting = listen();
      expect(listening.state.value, WakeState.paused);
      await phoneAnswers(tester);
      expect(phone.listens, isEmpty);

      phone.gates['cancel']!.complete();
      await starting;
      expect(phone.listens, hasLength(1));
    });

    for (final (String how, Future<void> Function() end)
        in <(String, Future<void> Function())>[
          ('done', () => phone.words('merhaba', isFinal: true)),
          ('failure', () => phone.end(failure: 'interrupted')),
          ('cancel', () => recogniser.cancel()),
        ]) {
      testWake('gives the microphone back after its $how', (
        WidgetTester tester,
      ) async {
        final WakeListen listening = await wake();
        await listen();
        await tester.pump();
        expect(phone.wakes, hasLength(1));

        await end();
        await phoneAnswers(tester);
        expect(phone.wakes, hasLength(2));
        expect(listening.state.value, WakeState.waiting);
      });
    }

    testWake('gives it back only after a cancelled listen closed', (
      WidgetTester tester,
    ) async {
      await wake();
      await listen();
      phone.gates['cancel'] = Completer<void>();
      final Future<void> cancelling = recogniser.cancel();
      await phoneAnswers(tester);
      expect(phone.wakes, hasLength(1));

      phone.gates['cancel']!.complete();
      await cancelling;
      await phoneAnswers(tester);
      expect(phone.wakes, hasLength(2));
    });

    // The listen that wanted the microphone learns why it got none.
    testWake('fails when the wake cannot be closed', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      phone.broken = 'cancel';
      await listen();
      phone.broken = null;

      expect(heard, <String>['listen interrupted']);
      expect(phone.listens, isEmpty);

      await phoneAnswers(tester);
      expect(listening.state.value, WakeState.waiting);

      // Only because this phone refused to close the first one.
      phone.overlapped = false;
    });

    testWake('gives it back after a refusal', (WidgetTester tester) async {
      final WakeListen listening = await wake();
      phone.supported = false;
      await listen();
      await tester.pump();

      expect(heard, <String>['listen unavailable']);
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('keeps it for a listen started from its onDone', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listen(onDone: listen);
      await phone.words('bir', isFinal: true);
      await phoneAnswers(tester);
      expect(phone.listens, hasLength(2));
      expect(phone.wakes, hasLength(1));

      await phone.words('iki', isFinal: true);
      await tester.pump();
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('gives it back even when the app throws from onDone', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listen(onDone: () => throw StateError('in the app'));
      final List<Object> errors = await errorsOf(
        () => phone.words('bir', isFinal: true),
      );
      await tester.pump();

      expect(errors, <Matcher>[isStateError]);
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('leaves a wake the app paused paused', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listening.pause();
      await listen();
      await recogniser.cancel();
      await phoneAnswers(tester);

      expect(listening.state.value, WakeState.paused);
      expect(phone.wakes, hasLength(1));
    });

    testWake('makes a new wake wait until it ended', (
      WidgetTester tester,
    ) async {
      await listen();
      final WakeListen listening = await wake();
      expect(listening.state.value, WakeState.paused);
      expect(phone.wakes, isEmpty);

      await recogniser.cancel();
      await phoneAnswers(tester);
      expect(listening.state.value, WakeState.waiting);
    });

    testWake('is ended by stop and cancel, which leave the wake alone', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await recogniser.stop();
      await recogniser.cancel();
      await tester.pump();

      expect(listening.state.value, WakeState.waiting);
      expect(phone.methods, isNot(contains('cancel')));
    });
  });

  group('a microphone that closed by itself', () {
    testWake('opens again after 1 s with a new id', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      final int first = phone.lastWakeId;
      await phone.phrase('Hey Kalem bir');
      await phone.end(id: first);
      expect(listening.state.value, WakeState.opening);
      await tester.pump(const Duration(milliseconds: 999));
      expect(phone.wakes, hasLength(1));

      await tester.pump(const Duration(milliseconds: 1));
      expect(phone.lastWakeId, greaterThan(first));
      expect(listening.state.value, WakeState.waiting);
      await tester.pump(const Duration(seconds: 30));
      expect(heard, <String>['wake Hey Kalem (Hey Kalem bir)', 'words bir']);
    });

    testWake('is waited for by a resume while it opens again', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      phone.gates['wake'] = Completer<void>();
      await phone.end(id: phone.lastWakeId);
      await tester.pump(const Duration(seconds: 1));
      bool isDone = false;
      final Future<void> resuming = listening.resume().then(
        (_) => isDone = true,
      );
      await phoneAnswers(tester);
      expect(isDone, isFalse);

      phone.gates['wake']!.complete();
      await resuming;
      expect(listening.state.value, WakeState.waiting);
    });

    // A phone call holds the microphone for minutes.
    testWake('is asked for less and less often, until it opens', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      phone.broken = 'wake';
      await phone.end(id: phone.lastWakeId);
      int asked = 1;
      for (final int seconds in <int>[1, 2, 4, 8, 8, 8]) {
        await tester.pump(
          Duration(seconds: seconds) - const Duration(milliseconds: 1),
        );
        expect(phone.wakes, hasLength(asked));
        await tester.pump(const Duration(milliseconds: 1));
        expect(phone.wakes, hasLength(++asked));
        expect(listening.state.value, WakeState.opening);
      }

      phone.broken = null;
      await tester.pump(const Duration(seconds: 8));
      expect(listening.state.value, WakeState.waiting);
      expect(heard, isEmpty);
    });

    // Android opens the microphone during a call, and takes it away again.
    testWake('waits longer too when it closes right after it opened', (
      WidgetTester tester,
    ) async {
      await wake();
      await phone.end(id: phone.lastWakeId);
      await tester.pump(const Duration(seconds: 1));
      expect(phone.wakes, hasLength(2));

      await phone.end(id: phone.lastWakeId);
      await tester.pump(const Duration(seconds: 1));
      expect(phone.wakes, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
      expect(phone.wakes, hasLength(3));

      await tester.pump(const Duration(seconds: 5));
      await phone.end(id: phone.lastWakeId);
      await tester.pump(const Duration(seconds: 1));
      expect(phone.wakes, hasLength(4));
    });

    for (final String failure in <String>['permissionDenied', 'unavailable']) {
      testWake('ends the wake at once when a retry meets $failure', (
        WidgetTester tester,
      ) async {
        await wake();
        if (failure == 'permissionDenied') {
          phone.permission = 'denied';
        } else {
          phone
            ..broken = 'wake'
            ..errorCode = 'unavailable';
        }
        await phone.end(id: phone.lastWakeId);
        await tester.pump(const Duration(seconds: 1));

        expect(heard, <String>[failure]);
      });
    }

    testWake('stays closed when the app leaves before the second is over', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await phone.end(id: phone.lastWakeId);
      await appBecomes(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 5));

      expect(phone.wakes, hasLength(1));
      expect(listening.state.value, WakeState.paused);
    });

    testWake('ends the wake when it names a failure', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await phone.phrase('Hey Kalem');
      await phone.end(id: phone.lastWakeId, failure: 'interrupted');
      await tester.pump(const Duration(seconds: 30));

      expect(listening.state.value, WakeState.ended);
      expect(heard, <String>['wake Hey Kalem (Hey Kalem)', 'interrupted']);
      expect(phone.wakes, hasLength(1));
    });
  });

  group('stop', () {
    Future<void> expectEnded(WidgetTester tester, WakeListen listening) async {
      final List<String> before = List<String>.of(heard);
      final int opened = phone.wakes.length;
      await listening.stop();
      await listening.stop();
      await listening.pause();
      await listening.resume();
      await appBecomes(AppLifecycleState.paused);
      await appBecomes(AppLifecycleState.resumed);
      await phone.phrase('Hey Kalem sil', round: 9, isFinal: true);
      await tester.pump(const Duration(seconds: 30));

      expect(listening.state.value, WakeState.ended);
      expect(heard, before);
      expect(phone.wakes, hasLength(opened));
    }

    testWake('while waiting', (WidgetTester tester) async {
      final WakeListen listening = await wake();
      await expectEnded(tester, listening);
      expect(phone.calls.last.method, 'cancel');
    });

    testWake('while woken', (WidgetTester tester) async {
      final WakeListen listening = await wake();
      await phone.phrase('Hey Kalem', isFinal: true);
      await expectEnded(tester, listening);
    });

    testWake('while paused', (WidgetTester tester) async {
      final WakeListen listening = await wake();
      await listening.pause();
      await expectEnded(tester, listening);
    });

    testWake('while it waits to open again', (WidgetTester tester) async {
      final WakeListen listening = await wake();
      await phone.end(id: phone.lastWakeId);
      await expectEnded(tester, listening);
    });

    testWake('while a listen holds the microphone', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listen();
      await listening.stop();
      await recogniser.cancel();
      await expectEnded(tester, listening);
    });

    testWake('while the microphone is still opening closes it again', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake();
      await listening.pause();
      phone.gates['wake'] = Completer<void>();
      final Future<void> resuming = listening.resume();
      await tester.pump();
      final Future<void> stopping = listening.stop();
      phone.gates['wake']!.complete();
      await resuming;
      await stopping;

      expect(phone.calls.last.method, 'cancel');
      expect(phone.calls.last.arguments, phone.lastWakeId);
      await expectEnded(tester, listening);
    });
  });

  group('a second wake', () {
    testWake('ends the first without a callback, then opens', (
      WidgetTester tester,
    ) async {
      final WakeListen first = await wake(name: 'first ');
      phone.gates['cancel'] = Completer<void>();
      final Future<WakeListen> starting = wake(name: 'second ');
      await phoneAnswers(tester);
      expect(first.state.value, WakeState.ended);
      expect(phone.wakes, hasLength(1));

      phone.gates['cancel']!.complete();
      final WakeListen second = await starting;
      await phone.phrase('Hey Kalem sil', isFinal: true);
      expect(second.state.value, WakeState.waiting);
      expect(heard.last, 'second command Hey Kalem: sil');
      expect(heard, everyElement(startsWith('second')));
    });

    testWake('takes over from one that is still opening', (_) async {
      final Future<WakeListen> starting = wake(name: 'first ');
      final WakeListen second = await wake(name: 'second ');
      final WakeListen first = await starting;

      expect(first.state.value, WakeState.ended);
      expect(second.state.value, WakeState.waiting);
      expect(phone.wakes, hasLength(1));
      expect(heard, isEmpty);
    });

    testWake('may be started from the state of the first', (_) async {
      final WakeListen first = await wake(name: 'first ');
      late Future<WakeListen> third;
      first.state.addListener(() => third = wake(name: 'third '));
      final WakeListen second = await wake(name: 'second ');

      expect(second.state.value, WakeState.ended);
      expect((await third).state.value, WakeState.waiting);
      expect(phone.wakes, hasLength(2));
    });
  });

  group('an app callback', () {
    Never fail() => throw StateError('in the app');

    testWake('that throws leaves the error to the app and the call to go on', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake(
        onWake: (_) => fail(),
        onWords: (_) => fail(),
        onCommand: (WakeCommand command) {
          heard.add(command.words);
          fail();
        },
        onLevel: (_) => fail(),
      );
      final List<Object> errors = await errorsOf(() async {
        await phone.level(0.5, id: phone.lastWakeId);
        await phone.phrase('Hey Kalem sil', isFinal: true);
      });
      await tester.pump();

      expect(errors, List<Matcher>.filled(4, isStateError));
      expect(heard, <String>['sil']);
      expect(listening.state.value, WakeState.waiting);
      expect(phone.wakeCommands, <bool>[true, false]);
    });

    testWake('that throws from onDismiss or onFailure does no harm either', (
      WidgetTester tester,
    ) async {
      final WakeListen listening = await wake(
        onDismiss: fail,
        onFailure: (_) => fail(),
      );
      final List<Object> errors = await errorsOf(() async {
        await phone.phrase('Hey Kalem');
        await phone.phrase('Tamam geliyorum her kalem', closes: true);
      });
      expect(listening.state.value, WakeState.waiting);

      errors.addAll(
        await errorsOf(
          () => phone.end(id: phone.lastWakeId, failure: 'interrupted'),
        ),
      );
      expect(errors, <Matcher>[isStateError, isStateError]);
      expect(listening.state.value, WakeState.ended);
    });

    for (final (String action, WakeState state) in <(String, WakeState)>[
      ('stop', WakeState.ended),
      ('pause', WakeState.paused),
      ('listen', WakeState.paused),
    ]) {
      Future<void> act(WakeListen listening) => switch (action) {
        'stop' => listening.stop(),
        'pause' => listening.pause(),
        _ => listen(),
      };

      testWake('may call $action from onWake', (WidgetTester tester) async {
        late final WakeListen listening;
        listening = await wake(onWake: (_) => act(listening));
        await phone.phrase('Hey Kalem sil', isFinal: true);
        await tester.pump(const Duration(seconds: 1));

        expect(listening.state.value, state);
        expect(heard, isEmpty);
        expect(phone.listens, hasLength(action == 'listen' ? 1 : 0));
      });

      testWake('may call $action from onWords', (WidgetTester tester) async {
        late final WakeListen listening;
        listening = await wake(onWords: (_) => act(listening));
        await phone.phrase('Hey Kalem sil', isFinal: true);
        await tester.pump(const Duration(seconds: 1));

        expect(listening.state.value, state);
        expect(heard, <String>['wake Hey Kalem (Hey Kalem sil)']);
      });

      testWake('may call $action from onCommand', (WidgetTester tester) async {
        late final WakeListen listening;
        listening = await wake(onCommand: (_) => act(listening));
        await phone.phrase('Hey Kalem sil', isFinal: true);
        await tester.pump(const Duration(seconds: 1));

        expect(listening.state.value, state);
      });

      testWake('may call $action from onDismiss', (WidgetTester tester) async {
        late final WakeListen listening;
        listening = await wake(onDismiss: () => act(listening));
        await phone.phrase('Hey Kalem');
        await phone.phrase('Tamam geliyorum her kalem', closes: true);
        await tester.pump(const Duration(seconds: 1));

        expect(listening.state.value, state);
      });
    }

    testWake('may stop the wake from its state, and hears nothing then', (
      _,
    ) async {
      final WakeListen listening = await wake();
      listening.state.addListener(listening.stop);
      await phone.phrase('Hey Kalem sil', isFinal: true);

      expect(listening.state.value, WakeState.ended);
      expect(heard, isEmpty);
    });

    testWake('may start the next wake from onFailure', (
      WidgetTester tester,
    ) async {
      late Future<WakeListen> next;
      await wake(onFailure: (_) => next = wake(name: 'second '));
      await phone.end(id: phone.lastWakeId, failure: 'interrupted');

      expect((await next).state.value, WakeState.waiting);
    });
  });
}
