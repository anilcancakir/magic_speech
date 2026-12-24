import '../recognisers/speech_recogniser.dart';
import '../speech_failure.dart';
import '../speech_options.dart';
import '../speech_permission.dart';

/// The phone `Speech.fake` installs: a test says what it answers, plays the
/// words of a listen by hand, and asserts on what the app asked for.
///
/// It keeps the rules of the real one: a listen ends once, a second listen ends
/// the first quietly, and nothing follows a cancel.
class FakeSpeech implements SpeechRecogniser {
  FakeSpeech({
    this.supported = true,
    this.permission = SpeechPermission.granted,
    bool? granted,
  }) : _granted = granted ?? permission == SpeechPermission.granted;

  /// What `Speech.isSupported` answers. A listen fails with
  /// [SpeechFailure.unavailable] while it is false.
  bool supported;

  /// What `Speech.prepare` answers. A listen fails accordingly while it is not
  /// [SpeechPermission.granted].
  SpeechPermission permission;

  bool _granted;

  final List<String> _listenedLocales = <String>[];
  final List<SpeechOptions> _listenedOptions = <SpeechOptions>[];

  int _prepareCount = 0;
  int _stopCount = 0;
  int _cancelCount = 0;

  _FakeListen? _listen;

  /// The locale of every listen, oldest first, refused ones included.
  List<String> get listenedLocales =>
      List<String>.unmodifiable(_listenedLocales);

  /// The options of every listen, resolved against `Speech.defaults` and the
  /// built-in values, oldest first, refused ones included.
  List<SpeechOptions> get listenedOptions =>
      List<SpeechOptions>.unmodifiable(_listenedOptions);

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
    _listen = null;

    if (!supported) return onFailure(SpeechFailure.unavailable);

    switch (_ask()) {
      case SpeechPermission.granted:
        _listen = _FakeListen(onWords, onFailure, onDone, onLevel);
        onOpen?.call();
      case SpeechPermission.denied:
        onFailure(SpeechFailure.permissionDenied);
      case SpeechPermission.unavailable:
        onFailure(SpeechFailure.unavailable);
      case SpeechPermission.interrupted:
        onFailure(SpeechFailure.interrupted);
    }
  }

  @override
  Future<void> stop() async {
    _stopCount++;
    _listen?.isStopped = true;
  }

  @override
  Future<void> cancel() async {
    _cancelCount++;
    _listen = null;
  }

  SpeechPermission _ask() {
    _granted = permission == SpeechPermission.granted;

    return permission;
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
    failure == null ? listen.onDone() : listen.onFailure(failure);
  }

  _FakeListen _running(String action) {
    return _listen ??
        (throw StateError(
          'FakeSpeech.$action needs a running listen, but Speech.listen was '
          'not called or the listen has ended.',
        ));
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
