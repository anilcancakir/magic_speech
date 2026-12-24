import 'dart:async';

import '../recognisers/speech_recogniser.dart';
import '../speech_failure.dart';
import '../speech_options.dart';
import '../speech_permission.dart';
import '../wake/wake_handlers.dart';
import '../wake/wake_listen.dart';
import '../wake/wake_request.dart';
import '../wake/wake_session.dart';

/// The phone `Speech.fake` installs: a test says what it answers, plays the
/// words of a listen by hand, and asserts on what the app asked for.
///
/// It keeps the rules of the real one: a listen ends once, a second listen ends
/// the first quietly, and nothing follows a cancel. A wake runs the very rules
/// of the phone, its timers and the app's lifecycle included, so test it in
/// `testWidgets` and move time with `pump`.
class FakeSpeech implements SpeechRecogniser {
  FakeSpeech({
    this.supported = true,
    this.wakeSupported = true,
    this.permission = SpeechPermission.granted,
    bool? granted,
  }) : _granted = granted ?? permission == SpeechPermission.granted;

  /// What `Speech.isSupported` answers. A listen fails with
  /// [SpeechFailure.unavailable] while it is false.
  bool supported;

  /// What `Speech.isWakeSupported` answers, whatever [supported] says. A wake
  /// fails with [SpeechFailure.unavailable] while it is false.
  bool wakeSupported;

  /// What `Speech.prepare` answers. A listen and a wake fail accordingly while
  /// it is not [SpeechPermission.granted].
  SpeechPermission permission;

  bool _granted;

  final List<String> _listenedLocales = <String>[];
  final List<SpeechOptions> _listenedOptions = <SpeechOptions>[];
  final List<WakeRequest> _wakeRequests = <WakeRequest>[];

  int _prepareCount = 0;
  int _stopCount = 0;
  int _cancelCount = 0;

  _FakeListen? _listen;

  late final _FakeWakePhone _wakePhone = _FakeWakePhone(this);
  WakeSession? _wake;

  /// The locale of every listen, oldest first, refused ones included.
  List<String> get listenedLocales =>
      List<String>.unmodifiable(_listenedLocales);

  /// The options of every listen, resolved against `Speech.defaults` and the
  /// built-in values, oldest first, refused ones included.
  List<SpeechOptions> get listenedOptions =>
      List<SpeechOptions>.unmodifiable(_listenedOptions);

  /// What every `Speech.wake` asked for, oldest first, refused ones included.
  List<WakeRequest> get wakeRequests =>
      List<WakeRequest>.unmodifiable(_wakeRequests);

  /// How often the app called `Speech.prepare` itself.
  int get prepareCount => _prepareCount;

  /// How often the app called `Speech.stop`.
  int get stopCount => _stopCount;

  /// How often the app called `Speech.cancel`.
  int get cancelCount => _cancelCount;

  /// Whether a listen is running, one that was stopped and still waits for its
  /// last words included.
  bool get isListening => _listen != null;

  // ---------------------------------------------------------------------------
  // The phone
  // ---------------------------------------------------------------------------

  @override
  Future<bool> isSupported(String localeId) async => supported;

  @override
  Future<bool> hasPermission() async => _granted;

  @override
  Future<SpeechPermission> prepare() async {
    _prepareCount++;

    return _ask();
  }

  @override
  Future<void> listen({
    required String localeId,
    required SpeechOptions options,
    required SpeechWordsListener onWords,
    required void Function(SpeechFailure failure) onFailure,
    required void Function() onDone,
    void Function()? onOpen,
    void Function(double level)? onLevel,
  }) async {
    _listenedLocales.add(localeId);
    _listenedOptions.add(options);
    final _FakeListen listen = _listen = _FakeListen(
      onWords,
      onFailure,
      onDone,
      onLevel,
    );
    _wake?.hold();
    // The app may have cancelled it from a listener of the wake's state.
    if (!identical(_listen, listen)) return;

    final SpeechFailure? refusal = _refusal(isSupported: supported);
    if (refusal != null) {
      _listen = null;
      return _givingBack(() => onFailure(refusal));
    }

    onOpen?.call();
  }

  @override
  Future<void> stop() async {
    _stopCount++;
    _listen?.isStopped = true;
  }

  @override
  Future<void> cancel() async {
    _cancelCount++;
    if (_listen == null) return;

    _listen = null;
    _wake?.release();
  }

  @override
  Future<bool> isWakeSupported(String localeId) async => wakeSupported;

  @override
  Future<WakeListen> wake({
    required WakeRequest request,
    required WakeHandlers handlers,
  }) async {
    _wakeRequests.add(request);

    final WakeSession? previous = _wake;
    final WakeSession wake = _wake = WakeSession(
      phone: _wakePhone,
      request: request,
      handlers: handlers,
      isHeld: _listen != null,
    );
    await previous?.stop();
    await wake.start();

    return wake;
  }

  SpeechPermission _ask() {
    _granted = permission == SpeechPermission.granted;

    return permission;
  }

  /// Why no microphone opens, null when it does. Asks for the permission as the
  /// phone does.
  SpeechFailure? _refusal({required bool isSupported}) {
    if (!isSupported) return SpeechFailure.unavailable;

    return switch (_ask()) {
      SpeechPermission.granted => null,
      SpeechPermission.denied => SpeechFailure.permissionDenied,
      SpeechPermission.unavailable => SpeechFailure.unavailable,
      SpeechPermission.interrupted => SpeechFailure.interrupted,
    };
  }

  /// Runs the last callback of a listen, then gives the microphone back to the
  /// wake unless the callback started the next listen.
  void _givingBack(void Function() callback) {
    try {
      callback();
    } finally {
      if (_listen == null) _wake?.release();
    }
  }

  // ---------------------------------------------------------------------------
  // Playing a listen
  // ---------------------------------------------------------------------------

  /// Plays [words] as everything heard so far. Empty words and the same words
  /// once more are silence, which the app does not hear about. Final words end
  /// the listen as [finish] does.
  ///
  /// Throws a [StateError] when no listen is running.
  void hear(String words, {bool isFinal = false}) {
    final _FakeListen listen = _running('hear');
    final bool isNew = words.isNotEmpty && words != listen.words;
    if (isNew) listen.words = words;
    if (isFinal) return finish();

    if (isNew) listen.onWords(words, false);
  }

  /// Plays how loud the microphone is, from 0 (quiet) to 1 (loud).
  ///
  /// Throws a [StateError] when no listen is running.
  void level(double level) => _running('level').onLevel?.call(level);

  /// Ends the listen with [failure]. After `Speech.stop` it ends as [finish]
  /// does: the phone no longer reports a failure to the app then.
  ///
  /// Throws a [StateError] when no listen is running.
  void fail(SpeechFailure failure) {
    final _FakeListen listen = _running('fail');

    listen.isStopped ? finish() : _end(listen, failure);
  }

  /// Closes the microphone: the words so far become the final ones, then
  /// `onDone` follows. Without any the listen fails with
  /// [SpeechFailure.nothingHeard], unless the app called `Speech.stop`.
  ///
  /// Throws a [StateError] when no listen is running.
  void finish() {
    final _FakeListen listen = _running('finish');
    if (listen.words.isEmpty) {
      return _end(listen, listen.isStopped ? null : SpeechFailure.nothingHeard);
    }

    try {
      listen.onWords(listen.words, true);
    } finally {
      _end(listen, null);
    }
  }

  void _end(_FakeListen listen, SpeechFailure? failure) {
    // The app may have left it from its last onWords.
    if (!identical(_listen, listen)) return;

    // Cleared first, so that the callback can start the next listen.
    _listen = null;
    _givingBack(
      () => failure == null ? listen.onDone() : listen.onFailure(failure),
    );
  }

  _FakeListen _running(String action) {
    return _listen ??
        (throw StateError(
          'FakeSpeech.$action needs a running listen, but Speech.listen was '
          'not called or the listen has ended.',
        ));
  }

  // ---------------------------------------------------------------------------
  // Playing a wake
  // ---------------------------------------------------------------------------

  /// Plays [words] as the text of the phrase being spoken, the wake phrase
  /// included, the way the phone reports it.
  ///
  /// [closes] says that the phone will not revise the text any more, which
  /// decides whether it was the wake phrase. [isFinal] says that the silence
  /// after it was heard too: it closes the phrase, and hands the command over
  /// if there is one. The next [hearWake] then starts anew.
  ///
  /// ```dart
  /// speech.hearWake('Hey Kalem');
  /// speech.hearWake('Hey Kalem lights off', isFinal: true);
  /// ```
  ///
  /// Throws a [StateError] while no wake has its microphone open. A wake that
  /// was paused for a listen opens a moment after the listen ended: `pump`
  /// first.
  void hearWake(String words, {bool closes = false, bool isFinal = false}) {
    final WakeSession? wake = _wake;
    if (wake == null || !wake.isListening) {
      throw StateError(
        'FakeSpeech.hearWake needs a wake that is listening, but '
        '${wake == null ? 'Speech.wake was not called' : 'its state is '
                  '${wake.state.value.name}'}.',
      );
    }

    _wakePhone.report(wake, words, closes: closes, isFinal: isFinal);
  }

  // ---------------------------------------------------------------------------
  // Assertions
  // ---------------------------------------------------------------------------

  /// Assert that the app called `Speech.prepare`.
  void assertPrepared() => _assertCalled('prepare', _prepareCount);

  /// Assert that the app listened in [localeId] at least once.
  void assertListened(String localeId) {
    if (_listenedLocales.contains(localeId)) return;

    throw AssertionError(
      _listenedLocales.isEmpty
          ? 'Expected a listen in "$localeId", but there was none.'
          : 'Expected a listen in "$localeId", but the locales were: '
                '${_listenedLocales.join(', ')}.',
    );
  }

  /// Assert that the app never called `Speech.listen`.
  void assertNothingListened() {
    if (_listenedLocales.isEmpty) return;

    throw AssertionError(
      'Expected no listen, but the locales were: '
      '${_listenedLocales.join(', ')}.',
    );
  }

  /// Assert that the app waited for [phrase] with `Speech.wake` at least once.
  void assertWakeListened(String phrase) {
    final List<String> phrases = <String>[
      for (final WakeRequest request in _wakeRequests) ...request.phrases,
    ];
    if (phrases.contains(phrase)) return;

    throw AssertionError(
      phrases.isEmpty
          ? 'Expected a wake for "$phrase", but there was none.'
          : 'Expected a wake for "$phrase", but the phrases were: '
                '${phrases.join(', ')}.',
    );
  }

  /// Assert that the app called `Speech.stop`.
  void assertStopped() => _assertCalled('stop', _stopCount);

  /// Assert that the app called `Speech.cancel`.
  void assertCancelled() => _assertCalled('cancel', _cancelCount);

  void _assertCalled(String method, int count) {
    if (count > 0) return;

    throw AssertionError(
      'Expected Speech.$method to have been called, but it was not.',
    );
  }
}

/// The microphone of the fake's wakes. It numbers the reports as the phone
/// does; what they mean is up to [WakeSession].
class _FakeWakePhone implements WakePhone {
  _FakeWakePhone(this._speech);

  final FakeSpeech _speech;

  int _lastId = 0;
  int _round = 1;

  /// The text that no report closed yet.
  String _openWords = '';

  void report(
    WakeSession wake,
    String words, {
    required bool closes,
    required bool isFinal,
  }) {
    // Counted first: a callback may open the next microphone.
    final int round = _round;
    if (isFinal) _round++;
    _openWords = closes || isFinal ? '' : words;

    wake.hear(
      id: _lastId,
      round: round,
      words: words,
      closes: closes || isFinal,
      isFinal: isFinal,
    );
  }

  @override
  Future<SpeechFailure?> open(
    WakeRequest request,
    WakeMicrophone microphone,
  ) async {
    final SpeechFailure? refusal = _speech._refusal(
      isSupported: _speech.wakeSupported,
    );
    if (refusal != null) return refusal;

    microphone.id = ++_lastId;
    _round = 1;
    _openWords = '';

    return null;
  }

  @override
  Future<void> close(WakeMicrophone microphone) async {}

  @override
  Future<void> takeCommand(
    WakeMicrophone microphone, {
    required bool on,
  }) async {}

  /// Answers the final text a moment later, as the phone does.
  @override
  Future<void> finishRound(WakeMicrophone microphone) async {
    scheduleMicrotask(() {
      final WakeSession? wake = _speech._wake;
      if (wake == null || !microphone.isWanted) return;

      report(wake, _openWords, closes: true, isFinal: true);
    });
  }
}

class _FakeListen {
  _FakeListen(this.onWords, this.onFailure, this.onDone, this.onLevel);

  final SpeechWordsListener onWords;
  final void Function(SpeechFailure failure) onFailure;
  final void Function() onDone;
  final void Function(double level)? onLevel;

  /// Everything heard so far.
  String words = '';

  /// Whether the app asked for the end, so that silence is no failure.
  bool isStopped = false;
}
