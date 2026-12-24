import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../speech_failure.dart';
import 'wake_handlers.dart';
import 'wake_listen.dart';
import 'wake_matcher.dart';
import 'wake_options.dart';
import 'wake_request.dart';

/// Whether the person no longer sees the app. A permission prompt or an
/// incoming notification only makes it inactive.
bool get isAppAway => switch (WidgetsBinding.instance.lifecycleState) {
  AppLifecycleState.hidden ||
  AppLifecycleState.paused ||
  AppLifecycleState.detached => true,
  AppLifecycleState.resumed || AppLifecycleState.inactive || null => false,
};

/// One microphone of a [WakeSession], which opens a new one after each pause.
class WakeMicrophone {
  WakeMicrophone({required this.isFirst, required this.wantsLevels});

  /// Whether the wake never had an open microphone, so that nothing is known
  /// about the support of its locale yet.
  final bool isFirst;

  /// Whether the app takes the levels.
  final bool wantsLevels;

  /// What the reports about it carry. Set by the phone when it asks for the
  /// microphone, so null says that there is nothing to close.
  int? id;

  /// False from the moment the wake left it, which stops an opening halfway.
  bool isWanted = true;

  /// Whether the phone answered that it is open.
  bool isOpen = false;
}

/// What a [WakeSession] asks of the phone.
abstract interface class WakePhone {
  /// Opens [microphone] once every other one is closed, and answers why it
  /// stayed closed, if it did.
  Future<SpeechFailure?> open(WakeRequest request, WakeMicrophone microphone);

  Future<void> close(WakeMicrophone microphone);

  /// Whether a command is taken [on] [microphone], so that a silence ends the
  /// round.
  Future<void> takeCommand(WakeMicrophone microphone, {required bool on});

  /// Ends the round now, its final text included.
  Future<void> finishRound(WakeMicrophone microphone);
}

/// The rules of a wake: what a report means, how long each thing is waited
/// for, and who may hold the microphone.
///
/// The phone and its fake both drive this class, so they cannot disagree.
class WakeSession with WidgetsBindingObserver implements WakeListen {
  /// [isHeld] says that a `Speech.listen` has the microphone already.
  WakeSession({
    required this._phone,
    required this._request,
    required this._handlers,
    required this._isHeld,
  }) : _matcher = WakeMatcher(
         phrases: _request.phrases,
         localeId: _request.localeId,
         aliases: _request.options.aliases,
         eager: _request.options.eager,
         strict: _request.options.strict,
       );

  /// How long a light may vanish from the partial texts.
  static const Duration _lightBackWithin = Duration(milliseconds: 400);

  /// How long a new round has to light again.
  static const Duration _relitWithin = Duration(seconds: 1);

  /// How long a round that was ended may still bring its final text.
  static const Duration _finalTextWithin = Duration(milliseconds: 2500);

  /// How long a closed microphone is left alone, longer each time it does not
  /// stay open. The last one counts from then on.
  static const List<Duration> _reopenAfter = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
  ];

  /// How long a microphone has to stay open before the next one that closes
  /// counts as the first.
  static const Duration _steadyAfter = Duration(seconds: 5);

  final WakePhone _phone;
  final WakeRequest _request;
  final WakeHandlers _handlers;
  final WakeMatcher _matcher;

  final ValueNotifier<WakeState> _state = ValueNotifier<WakeState>(
    WakeState.opening,
  );

  /// Completes when the first attempt is over, whatever came of it.
  final Completer<void> _firstAttempt = Completer<void>();

  bool _isPausedByApp = false;
  bool _isHeld;

  /// The microphone that is open or opening.
  WakeMicrophone? _microphone;
  bool _hadMicrophone = false;

  /// The last attempt to open one, for everybody who waits for it.
  Future<void>? _opening;

  /// The last close, until the phone is through with it.
  Future<void>? _closing;

  /// The oldest round whose reports still count.
  int _round = 1;

  /// The call under way, from the light to its command.
  _Call? _call;

  Timer? _reopening;

  /// The reopenings since the microphone last stayed open.
  int _reopenings = 0;

  /// Runs until the microphone has stayed open.
  Timer? _steady;

  WakeOptions get _options => _request.options;

  bool get _isEnded => _state.value == WakeState.ended;

  @override
  ValueListenable<WakeState> get state => _state;

  /// Whether reports count: the microphone is open.
  bool get isListening => _microphone?.isOpen ?? false;

  // ---------------------------------------------------------------------------
  // Who may hold the microphone
  // ---------------------------------------------------------------------------

  /// Starts the wake. Completes once the microphone is open, the attempt failed
  /// or something else has to end first.
  Future<void> start() {
    // The next wake may have ended this one already.
    if (!_isEnded) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(_settle());
    }

    return _firstAttempt.future;
  }

  @override
  Future<void> pause() {
    _isPausedByApp = true;

    return _settle();
  }

  @override
  Future<void> resume() {
    _isPausedByApp = false;

    return _settle();
  }

  /// Leaves the microphone to a `Speech.listen`, until [release]. An error
  /// while closing is answered to that listen, which waits for it.
  void hold() {
    _isHeld = true;
    _settle().ignore();
  }

  void release() {
    _isHeld = false;
    unawaited(_settle());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    unawaited(_settle());
  }

  @override
  Future<void> stop() async {
    await (_isEnded ? _closing : _end());
  }

  /// Closes or opens the microphone, whichever the reasons to pause ask for.
  /// They are read anew each time, so none of them can lift another.
  Future<void> _settle() async {
    if (_isEnded) return;

    if (_isPausedByApp || _isHeld || isAppAway) {
      final Future<void>? closed = _letGo();
      _become(WakeState.paused);
      await closed;
    } else {
      if (_microphone == null && _reopening == null) _opening = _open();
      await _opening;
    }
  }

  Future<void> _open() async {
    final WakeMicrophone microphone = _microphone = WakeMicrophone(
      isFirst: !_hadMicrophone,
      wantsLevels: _handlers.onLevel != null,
    );
    _round = 1;
    _matcher.reset();

    _become(WakeState.opening);
    if (!microphone.isWanted) return;

    final SpeechFailure? refusal = await _phone.open(_request, microphone);
    if (!identical(_microphone, microphone)) return;

    if (refusal != null) {
      _microphone = null;
      return _refused(refusal);
    }

    microphone.isOpen = true;
    _hadMicrophone = true;
    _steady = Timer(_steadyAfter, () => _reopenings = 0);
    _become(WakeState.waiting);
  }

  void _refused(SpeechFailure refusal) {
    // Only an interruption may pass, and the first attempt answers the app's
    // own call.
    if (!_firstAttempt.isCompleted || refusal != SpeechFailure.interrupted) {
      return _fail(refusal);
    }

    _reopenLater();
  }

  /// A phone call holds the microphone for minutes, so there is no last try.
  void _reopenLater() {
    final Duration after =
        _reopenAfter[min(_reopenings, _reopenAfter.length - 1)];
    _reopenings++;
    _reopening = Timer(after, () {
      _reopening = null;
      unawaited(_opening = _open());
    });
    _become(WakeState.opening);
  }

  /// Drops everything that belongs to the microphone, and closes it if the
  /// phone ever heard of it. Whoever asks while it still closes waits as well.
  Future<void>? _letGo() {
    _reopening?.cancel();
    _reopening = null;
    _reopenings = 0;
    _steady?.cancel();
    _dropCall();

    final WakeMicrophone? microphone = _microphone;
    _microphone = null;
    microphone?.isWanted = false;

    return microphone?.id == null ? _closing : _close(microphone!);
  }

  Future<void> _close(WakeMicrophone microphone) {
    final Future<void> closing = _closing = _phone.close(microphone);
    closing.whenComplete(() {
      if (identical(_closing, closing)) _closing = null;
    }).ignore();

    return closing;
  }

  void _fail(SpeechFailure failure) {
    unawaited(_end());
    _run(() => _handlers.onFailure(failure));
  }

  Future<void> _end() async {
    WidgetsBinding.instance.removeObserver(this);
    final Future<void>? closed = _letGo();
    _become(WakeState.ended);
    await closed;
  }

  void _become(WakeState state) {
    _state.value = state;

    if (state == WakeState.opening || _firstAttempt.isCompleted) return;
    _firstAttempt.complete();
  }

  // ---------------------------------------------------------------------------
  // What the phone reports
  // ---------------------------------------------------------------------------

  /// Takes the text of the open phrase of [round]. [closes] says that no later
  /// report revises it, and [isFinal] that the round is over, which closes it
  /// too.
  void hear({
    required int id,
    required int round,
    required String words,
    required bool closes,
    required bool isFinal,
  }) {
    if (!isListening || id != _microphone?.id || round < _round) return;
    if (round > _round) _enterRound(round);

    // Counted first, so that the callbacks below find the round over.
    if (isFinal) _round = round + 1;

    final WakeStanding standing = _matcher.hear(words, closes: closes);
    switch (standing.stage) {
      case WakeStage.waiting:
        _call?.dismissal ??= _dismissAfter(_lightBackWithin);
      case WakeStage.dismissed:
        if (_call != null) _dismiss();
      case WakeStage.lit:
        _follow(standing);
      case WakeStage.confirmed:
        final _Call? call = _follow(standing);
        if (call != null) _confirm(call, round: round, isFinal: isFinal);
    }
  }

  void hearLevel({required int id, required double level}) {
    if (!isListening || id != _microphone?.id) return;

    _tell(() => _handlers.onLevel?.call(level));
  }

  /// The microphone closed. Without a [failure] it was a call, a changed
  /// microphone or the like, which passes.
  void hearEnd({required int id, required SpeechFailure? failure}) {
    if (id != _microphone?.id) return;

    // The phone closed it, so nothing asks for that again.
    _microphone!.isWanted = false;
    _microphone = null;
    _steady?.cancel();
    _dropCall();

    failure == null ? _reopenLater() : _fail(failure);
  }

  /// A round that starts without the final text of the one before replays what
  /// was said last, so a light has to be found once more.
  void _enterRound(int round) {
    _round = round;

    final _Call? call = _call;
    if (call != null && call.isConfirmed) return;

    _matcher.reset();
    call?.dismissal?.cancel();
    call?.dismissal = _dismissAfter(_relitWithin);
  }

  // ---------------------------------------------------------------------------
  // A call: from the light to its command
  // ---------------------------------------------------------------------------

  /// Takes what [standing] says into the call, starting one if none is under
  /// way, and answers it, or null when the app left it from a callback.
  _Call? _follow(WakeStanding standing) {
    final _Call call = _call ?? _wake(standing);
    if (!identical(_call, call)) return null;

    call
      ..phrase = standing.phrase!
      ..heard = standing.heard
      ..dismissal?.cancel()
      ..dismissal = null;

    if (standing.command != call.words) {
      call.words = standing.command;
      _tell(() => _handlers.onWords?.call(call.words));
    }

    return identical(_call, call) ? call : null;
  }

  _Call _wake(WakeStanding standing) {
    final _Call call = _call = _Call(standing.phrase!);
    call.longest = Timer(_options.commandFor, () => _cut(call));
    unawaited(_phone.takeCommand(_microphone!, on: true));

    _become(WakeState.woken);
    if (identical(_call, call)) {
      _tell(
        () => _handlers.onWake(
          WakeMatch(phrase: standing.phrase!, heard: standing.heard),
        ),
      );
    }

    return call;
  }

  void _confirm(_Call call, {required int round, required bool isFinal}) {
    call.confirmedIn ??= round;

    if (isFinal && (call.words.isNotEmpty || call.isCut)) {
      return _handOver(call);
    }

    if (call.words.isNotEmpty) {
      call.silence?.cancel();
      call.silence = null;
    } else if (!call.isCut) {
      call.silence ??= Timer(
        _options.commandWithin,
        () => _handOverNothing(call),
      );
    }
  }

  void _handOverNothing(_Call call) {
    // The round that holds the phrase is still open, and its final text would
    // wake once more.
    if (call.confirmedIn == _round) {
      unawaited(_phone.finishRound(_microphone!));
      _round++;
    }

    _handOver(call);
  }

  /// Ends a call that lasted too long, with the final text if it comes in time.
  /// Otherwise the last partial is judged as the text that closes the phrase.
  void _cut(_Call call) {
    call
      ..isCut = true
      ..silence?.cancel()
      ..longest = Timer(_finalTextWithin, () {
        _round++;
        if (!call.isConfirmed) {
          final WakeStanding closed = _matcher.hear(call.heard, closes: true);
          if (closed.stage != WakeStage.confirmed) return _dismiss();
        }
        _handOver(call);
      });
    unawaited(_phone.finishRound(_microphone!));
  }

  void _handOver(_Call call) {
    _matcher.reset();
    _closeCall();
    _tell(
      () => _handlers.onCommand(
        WakeCommand(phrase: call.phrase, words: call.words),
      ),
    );
  }

  Timer _dismissAfter(Duration time) => Timer(time, _dismiss);

  void _dismiss() {
    _closeCall();
    _tell(() => _handlers.onDismiss?.call());
  }

  /// Ends the call before the app hears of it, so that the app finds a wake
  /// that waits whatever its callback does.
  void _closeCall() {
    _dropCall();
    unawaited(_phone.takeCommand(_microphone!, on: false));
    _become(WakeState.waiting);
  }

  void _dropCall() {
    _call?.cancelTimers();
    _call = null;
  }

  // ---------------------------------------------------------------------------
  // The app
  // ---------------------------------------------------------------------------

  /// Runs [callback] unless a listener of [state] just stopped the wake.
  void _tell(void Function() callback) {
    if (!_isEnded) _run(callback);
  }

  /// Leaves an error of the app to the app, as an uncaught one of its zone, and
  /// goes on: one report may lead to several callbacks.
  static void _run(void Function() callback) {
    try {
      callback();
    } catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
}

/// One call of the phrase.
class _Call {
  _Call(this.phrase);

  String phrase;

  /// The text that brought the phrase or its command last.
  String heard = '';

  /// The command so far.
  String words = '';

  /// The round whose text confirmed the phrase, null while it is only lit.
  int? confirmedIn;

  /// Whether it lasted too long and only the final text is awaited.
  bool isCut = false;

  /// Runs while the light is gone.
  Timer? dismissal;

  /// Runs while the phrase stands alone.
  Timer? silence;

  Timer? longest;

  bool get isConfirmed => confirmedIn != null;

  void cancelTimers() {
    dismissal?.cancel();
    silence?.cancel();
    longest?.cancel();
  }
}
