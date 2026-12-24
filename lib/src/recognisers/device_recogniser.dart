import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:magic/magic.dart' show MagicPlatform;

import '../speech_failure.dart';
import '../speech_options.dart';
import '../speech_permission.dart';
import '../wake/wake_handlers.dart';
import '../wake/wake_listen.dart';
import '../wake/wake_request.dart';
import '../wake/wake_session.dart';
import 'speech_recogniser.dart';

/// The phone's own recogniser, through the native half on `magic_speech`.
///
/// The native half opens a recogniser that stays on the device, or none, and
/// reports what it hears. The rules of a listen live here: when a silence ends
/// it, which words are the final ones, and that it ends once. Every listen has
/// an id that each call and each report repeats, so a late report about an
/// ended listen never reaches the next one.
///
/// The rules of a wake live in [WakeSession]. It shares the ids and the
/// handler, and gives the microphone to every listen.
class DeviceRecogniser implements SpeechRecogniser, WakePhone {
  DeviceRecogniser({@visibleForTesting this._isWeb = kIsWeb});

  static const MethodChannel _phone = MethodChannel('magic_speech');

  /// How long a closed microphone may still bring the last words.
  static const Duration _lastWordsWithin = Duration(milliseconds: 2500);

  final bool _isWeb;

  /// The listen the app is in. Only its callbacks are ever called.
  _Listen? _current;

  /// The last wake the app started, ended or not.
  WakeSession? _wake;

  /// The microphone asked to close last, null once it did. The phone has one,
  /// so the next opens after it.
  Future<void>? _closing;

  /// Starts at the time, so that no id repeats one from before a hot restart.
  int _lastId = DateTime.now().microsecondsSinceEpoch;

  /// The first message to the phone, which closes a listen that a Dart side
  /// from before a hot restart left open. Everything else waits for it.
  late final Future<void> _introduced = _phone.invokeMethod<void>('reset');

  Future<SpeechPermission>? _preparing;

  bool get _isPhone =>
      !_isWeb &&
      !MagicPlatform.isTvOS &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    await _introduced;

    return _phone.invokeMethod<T>(method, arguments);
  }

  @override
  Future<bool> isSupported(String localeId) =>
      _isKnownTo('isSupported', localeId);

  @override
  Future<bool> isWakeSupported(String localeId) =>
      _isKnownTo('isWakeSupported', localeId);

  Future<bool> _isKnownTo(String method, String localeId) async {
    try {
      return await _supports(method, localeId);
    } on PlatformException {
      // Nothing vouches for the device then.
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// What the phone answers [method] about [localeId], with an error left to
  /// the caller: a listen that got no answer is not on a phone that cannot do
  /// it.
  Future<bool> _supports(String method, String localeId) async =>
      _isPhone && (await _call<bool>(method, localeId) ?? false);

  @override
  Future<bool> hasPermission() async =>
      _isPhone && (await _call<bool>('hasPermission') ?? false);

  @override
  Future<SpeechPermission> prepare() async {
    if (!_isPhone) return SpeechPermission.unavailable;

    // Android refuses a second request while the first one is on screen.
    return _preparing ??= _prepare().whenComplete(() => _preparing = null);
  }

  Future<SpeechPermission> _prepare() async {
    final String? answer = await _call<String>('prepare');

    return SpeechPermission.values.byName(answer!);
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
    final _Listen? previous = _current?..close();
    final _Listen listen = _current = _Listen(
      id: ++_lastId,
      options: options,
      onWords: onWords,
      onFailure: onFailure,
      onDone: onDone,
      onLevel: onLevel,
    );

    // The phone recognises one listen at a time. An error while closing is
    // answered to this one, which waits for it.
    _wake?.hold();
    if (previous != null) _closeMicrophone(previous).ignore();

    final SpeechFailure? refusal = await _open(listen, localeId);
    if (!_isCurrent(listen)) return;
    if (refusal != null) return _end(listen, refusal);

    listen
      ..isOpen = true
      ..longest = Timer(
        options.listenFor!,
        () => _closeAndAwaitLastWords(listen),
      );
    _awaitWords(listen);

    // Last, so that an app that throws here leaves the timers running.
    onOpen?.call();
  }

  /// Opens the microphone for [listen], and answers why it stayed closed, if it
  /// did.
  Future<SpeechFailure?> _open(_Listen listen, String localeId) {
    return _openMicrophone(
      support: () => _supports('isSupported', localeId),
      isWanted: () => _isCurrent(listen),
      open: () {
        listen.lifecycle = AppLifecycleListener(
          onStateChange: (_) {
            if (isAppAway) _abandon(listen);
          },
        );

        // From here on the native half knows the listen. It closes the
        // microphone after listenFor on its own as well, in case no Dart side
        // is left to do it.
        listen.reachedPhone = true;
        final SpeechOptions options = listen.options;

        return _call<void>('listen', <String, Object?>{
          'id': listen.id,
          'localeId': localeId,
          'listenFor': options.listenFor!.inMilliseconds,
          'pauseFor': options.pauseFor!.inMilliseconds,
          'endOnSilence': options.endOnSilence,
          ..._recognition(options),
          'levels': listen.onLevel != null,
        });
      },
    );
  }

  /// The options that a listen and a wake send alike.
  static Map<String, Object?> _recognition(SpeechOptions options) {
    return <String, Object?>{
      'hints': options.hints,
      'punctuation': options.punctuation,
      'task': options.task!.name,
      'maskOffensiveWords': options.maskOffensiveWords,
      'otherAudio': options.otherAudio!.name,
      'bluetooth': options.bluetooth,
      'haptics': options.haptics,
    };
  }

  /// Runs [open] once nothing stands against a microphone, and answers what
  /// did, if anything. Stops halfway, without an answer, when it is no longer
  /// wanted.
  Future<SpeechFailure?> _openMicrophone({
    required Future<bool> Function() support,
    required bool Function() isWanted,
    required Future<void> Function() open,
  }) async {
    try {
      // 1. Only one is ever open.
      await _lastClosed();
      if (!isWanted()) return null;

      // 2. Nothing is asked or recorded unless the device itself can do it.
      if (!await support()) return SpeechFailure.unavailable;
      if (!isWanted()) return null;

      switch (await prepare()) {
        case SpeechPermission.granted:
          break;
        case SpeechPermission.denied:
          return SpeechFailure.permissionDenied;
        case SpeechPermission.unavailable:
          return SpeechFailure.unavailable;
        case SpeechPermission.interrupted:
          return SpeechFailure.interrupted;
      }
      if (!isWanted()) return null;

      // 3. No microphone opens, or stays open, behind another app.
      if (isAppAway) return SpeechFailure.interrupted;

      _phone.setMethodCallHandler(_heardFromPhone);
      await open();

      return null;
    } on PlatformException catch (error) {
      // Only a phone that names the locale as the reason is beyond a retry.
      return error.code == SpeechFailure.unavailable.name
          ? SpeechFailure.unavailable
          : SpeechFailure.interrupted;
    } on MissingPluginException {
      return SpeechFailure.unavailable;
    }
  }

  @override
  Future<void> stop() async {
    final _Listen? listen = _current;
    if (listen == null || listen.isClosing) return;

    listen.isStopped = true;

    // Nothing was heard before the microphone opened, so nothing follows.
    if (!listen.isOpen) return _abandon(listen);

    await _closeAndAwaitLastWords(listen);
  }

  @override
  Future<void> cancel() async {
    final _Listen? listen = _current?..close();
    if (listen == null) return;

    _current = null;
    final Future<void> closed = _closeMicrophone(listen);
    _wake?.release();
    await closed;
  }

  bool _isCurrent(_Listen listen) => identical(_current, listen);

  // ---------------------------------------------------------------------------
  // The microphone of a wake
  // ---------------------------------------------------------------------------

  @override
  Future<WakeListen> wake({
    required WakeRequest request,
    required WakeHandlers handlers,
  }) async {
    final WakeSession? previous = _wake;
    final WakeSession wake = _wake = WakeSession(
      phone: this,
      request: request,
      handlers: handlers,
      isHeld: _current != null,
    );

    // The next microphone waits for this one, and answers an error of it.
    previous?.stop().ignore();
    await wake.start();

    return wake;
  }

  @override
  Future<SpeechFailure?> open(WakeRequest request, WakeMicrophone microphone) {
    return _openMicrophone(
      support: () async =>
          !microphone.isFirst ||
          await _supports('isWakeSupported', request.localeId),
      isWanted: () => microphone.isWanted,
      open: () => _call<void>('wake', <String, Object?>{
        'id': microphone.id = ++_lastId,
        'localeId': request.localeId,
        'phrases': request.spellings,
        'silence': request.options.silence.inMilliseconds,
        ..._recognition(request.speech),
        'levels': microphone.wantsLevels,
      }),
    );
  }

  @override
  Future<void> close(WakeMicrophone microphone) => _cancel(microphone.id!);

  @override
  Future<void> takeCommand(WakeMicrophone microphone, {required bool on}) {
    return _call<void>('wakeCommand', <String, Object?>{
      'id': microphone.id,
      'on': on,
    });
  }

  @override
  Future<void> finishRound(WakeMicrophone microphone) {
    return _call<void>('wakeFinish', <String, Object?>{'id': microphone.id});
  }

  // ---------------------------------------------------------------------------
  // What the phone reports
  // ---------------------------------------------------------------------------

  Future<void> _heardFromPhone(MethodCall call) async {
    final Map<Object?, Object?> report =
        call.arguments as Map<Object?, Object?>;

    // Outside this handler, which would hand an error thrown by the app's own
    // callback to the native half instead of to the app.
    scheduleMicrotask(() {
      final _Listen? listen = _current;
      if (listen != null && report['id'] == listen.id) {
        _heardAboutListen(listen, call.method, report);
      } else {
        _heardAboutWake(call.method, report);
      }
    });
  }

  void _heardAboutListen(
    _Listen listen,
    String method,
    Map<Object?, Object?> report,
  ) {
    switch (method) {
      case 'words':
        _heardWords(
          listen,
          report['words']! as String,
          report['isFinal']! as bool,
        );
      case 'level':
        listen.onLevel?.call(report['level']! as double);
      case 'end':
        _heardEnd(listen, report['failure'] as String?);
    }
  }

  /// The wake compares the id itself, so a late report ends there.
  void _heardAboutWake(String method, Map<Object?, Object?> report) {
    final int id = report['id']! as int;

    switch (method) {
      case 'phrase':
        _wake?.hear(
          id: id,
          round: report['round']! as int,
          words: report['words']! as String,
          closes: report['closes']! as bool,
          isFinal: report['isFinal']! as bool,
        );
      case 'level':
        _wake?.hearLevel(id: id, level: report['level']! as double);
      case 'end':
        final String? failure = report['failure'] as String?;
        _wake?.hearEnd(
          id: id,
          failure: failure == null
              ? null
              : SpeechFailure.values.byName(failure),
        );
    }
  }

  void _heardWords(_Listen listen, String words, bool isFinal) {
    final bool isNew = words.isNotEmpty && words != listen.words;
    if (isNew) listen.words = words;
    if (isFinal) return _finish(listen);

    // A result without a new word is silence, and the pause runs on.
    if (!isNew) return;

    if (!listen.isClosing) _awaitWords(listen);
    listen.onWords(listen.words, false);
  }

  /// The microphone closed. A [failure] after the app or a silence closed it
  /// takes nothing away from the words that came before.
  void _heardEnd(_Listen listen, String? failure) {
    if (failure == null || listen.isClosing) return _finish(listen);

    _end(listen, SpeechFailure.values.byName(failure));
  }

  // ---------------------------------------------------------------------------
  // Ending a listen
  // ---------------------------------------------------------------------------

  /// Ends [listen] unless words come within its pause, if a silence ends it.
  void _awaitWords(_Listen listen) {
    if (!listen.options.endOnSilence!) return;

    listen.pause?.cancel();
    listen.pause = Timer(
      listen.options.pauseFor!,
      () => _closeAndAwaitLastWords(listen),
    );
  }

  /// Closes the microphone, and ends [listen] with the final words, or without
  /// them when they take too long.
  Future<void> _closeAndAwaitLastWords(_Listen listen) async {
    listen.close();
    listen.lastWords = Timer(_lastWordsWithin, () => _abandon(listen));

    try {
      await _call<void>('stop', listen.id);
    } on PlatformException {
      if (!_isCurrent(listen)) return;

      final Future<void> closed = _closeMicrophone(listen);
      _end(listen, SpeechFailure.interrupted);
      await closed;
    }
  }

  /// Ends [listen] at once with the words so far.
  Future<void> _abandon(_Listen listen) async {
    // Asked first, so that a listen the callback starts finds it closed.
    final Future<void> closed = _closeMicrophone(listen);
    _finish(listen);
    await closed;
  }

  /// Takes the microphone away from [listen], if it ever got it.
  Future<void> _closeMicrophone(_Listen listen) async {
    if (listen.reachedPhone) await _cancel(listen.id);
  }

  Future<void> _cancel(int id) => _closing = _call<void>('cancel', id);

  /// Waits for the microphone asked to close last. An error of it is thrown
  /// here, to the first that wants to open the next.
  Future<void> _lastClosed() async {
    final Future<void>? closing = _closing;
    if (closing == null) return;

    try {
      await closing;
    } finally {
      if (identical(_closing, closing)) _closing = null;
    }
  }

  /// Ends [listen] with the words so far as the final ones.
  void _finish(_Listen listen) {
    listen.close();
    if (listen.words.isEmpty) {
      return _end(listen, listen.isStopped ? null : SpeechFailure.nothingHeard);
    }

    try {
      listen.onWords(listen.words, true);
    } finally {
      _end(listen, null);
    }
  }

  void _end(_Listen listen, SpeechFailure? failure) {
    listen.close();

    // The app may have left it from its last onWords.
    if (!_isCurrent(listen)) return;

    // Cleared first, so that the callback can start the next listen.
    _current = null;
    try {
      failure == null ? listen.onDone() : listen.onFailure(failure);
    } finally {
      // The callback may have started the next listen.
      if (_current == null) _wake?.release();
    }
  }
}

/// One call of [DeviceRecogniser.listen].
class _Listen {
  _Listen({
    required this.id,
    required this.options,
    required this.onWords,
    required this.onFailure,
    required this.onDone,
    required this.onLevel,
  });

  final int id;
  final SpeechOptions options;
  final SpeechWordsListener onWords;
  final void Function(SpeechFailure failure) onFailure;
  final void Function() onDone;
  final void Function(double level)? onLevel;

  /// Everything heard so far.
  String words = '';

  /// Whether the native half was asked to open the microphone.
  bool reachedPhone = false;

  /// Whether the microphone opened.
  bool isOpen = false;

  /// Whether nothing but the last words is awaited.
  bool isClosing = false;

  /// Whether the app asked for the end, so that silence is no failure.
  bool isStopped = false;

  Timer? longest;
  Timer? pause;
  Timer? lastWords;
  AppLifecycleListener? lifecycle;

  /// Stops everything that could close the microphone once more.
  void close() {
    isClosing = true;
    longest?.cancel();
    pause?.cancel();
    lastWords?.cancel();
    lifecycle?.dispose();
    lifecycle = null;
  }
}
