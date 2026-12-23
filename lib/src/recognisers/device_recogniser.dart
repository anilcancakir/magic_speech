import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../speech_failure.dart';
import '../speech_permission.dart';
import 'speech_recogniser.dart';

/// The phone's own recogniser, through `speech_to_text` and held to the device.
///
/// On Android `speech_to_text` falls back to a networked recogniser when the
/// phone has none of its own, `onDevice` or not. So every listen asks the
/// platform first, on `magic_speech/on_device`, and opens no microphone when
/// the answer is no.
class DeviceRecogniser implements SpeechRecogniser {
  DeviceRecogniser([SpeechToText? speech]) : _speech = speech ?? SpeechToText();

  static const MethodChannel _onDevice = MethodChannel(
    'magic_speech/on_device',
  );

  /// How long a closed microphone may still bring the last words or the reason
  /// it closed.
  ///
  /// Longer than the two seconds after which `speech_to_text` turns the last
  /// words it reported into the final ones, so that those arrive first.
  static const Duration _lastWordsWithin = Duration(milliseconds: 2500);

  final SpeechToText _speech;

  /// The listen the app is in. Only its callbacks are ever called.
  _Listen? _current;

  /// The listen whose microphone `speech_to_text` reports on. It outlives
  /// [_current] while the last words of a stopped listen are awaited.
  _Listen? _microphone;

  Future<SpeechPermission>? _preparing;

  bool get _isPhone =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<bool> isSupported(String localeId) async {
    if (!_isPhone) return false;

    try {
      return await _onDevice.invokeMethod<bool>('isAvailable', localeId) ??
          false;
    } on MissingPluginException {
      // Without the native half nothing vouches for the device.
      return false;
    }
  }

  @override
  Future<bool> hasPermission() async => _isPhone && await _speech.hasPermission;

  @override
  Future<SpeechPermission> prepare() async {
    if (!_isPhone) return SpeechPermission.unavailable;

    // Android refuses a second request while the first one is on screen.
    return _preparing ??= _prepare().whenComplete(() => _preparing = null);
  }

  Future<SpeechPermission> _prepare() async {
    final bool ready;
    try {
      // Without this option Android asks for nearby devices next to the
      // microphone in an app that declares BLUETOOTH_CONNECT.
      ready = await _speech.initialize(
        options: <SpeechConfigOption>[SpeechToText.androidNoBluetooth],
      );
    } on PlatformException catch (error) {
      if (error.code != 'recognizerNotAvailable') rethrow;

      return SpeechPermission.unavailable;
    }

    // Set here because initialize ignores its listeners when it ran before.
    _speech
      ..errorListener = _heardError
      ..statusListener = _heardStatus;

    // iOS initialises once speech recognition is allowed, whatever the
    // microphone permission says.
    if (!await _speech.hasPermission) return SpeechPermission.denied;

    return ready ? SpeechPermission.granted : SpeechPermission.unavailable;
  }

  @override
  Future<void> listen({
    required String localeId,
    required SpeechWordsListener onWords,
    required void Function(SpeechFailure failure) onFailure,
    required void Function() onDone,
    required Duration listenFor,
    required Duration pauseFor,
  }) async {
    final _Listen listen = _Listen(onWords, onFailure, onDone);

    // 1. Take over from a running listen, whose callbacks stop here.
    final Future<void> closed = _closeMicrophone();
    _current = listen;
    await closed;

    // 2. Nothing is recorded unless the device itself can recognise it.
    if (!await isSupported(localeId)) {
      _fail(listen, SpeechFailure.unavailable);

      return;
    }
    if (!identical(_current, listen)) return;

    switch (await prepare()) {
      case SpeechPermission.granted:
        break;
      case SpeechPermission.denied:
        _fail(listen, SpeechFailure.permissionDenied);

        return;
      case SpeechPermission.unavailable:
        _fail(listen, SpeechFailure.unavailable);

        return;
    }

    // 3. A stopped listen may still be writing down its last words, and the
    //    phone recognises one listen at a time.
    await _microphone?.closed;
    if (!identical(_current, listen)) return;

    // 4. Open the microphone.
    try {
      await _speech.listen(
        onResult: (SpeechRecognitionResult result) =>
            _heard(listen, result.recognizedWords, result.finalResult),
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          onDevice: true,
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
          listenFor: listenFor,
          pauseFor: pauseFor,
        ),
      );
    } on ListenFailedException {
      _fail(listen, SpeechFailure.unavailable);

      return;
    }

    if (!identical(_current, listen)) return;

    // A recogniser that did not start reports nothing afterwards.
    if (!_speech.isListening) {
      _fail(listen, SpeechFailure.unavailable);

      return;
    }

    _microphone = listen;
  }

  @override
  Future<void> stop() async {
    final _Listen? listen = _current;
    if (listen == null) return;

    // Nothing was heard before the microphone opened, so nothing follows.
    if (!identical(_microphone, listen)) {
      _end(listen, listen.onDone);
      await _speech.cancel();

      return;
    }

    if (listen.isClosing) return;

    _awaitLastWords(listen);
    await _speech.stop();
  }

  @override
  Future<void> cancel() {
    _current = null;

    return _closeMicrophone();
  }

  /// Drops what the microphone hears. A stopped listen has closed it already
  /// and is left to finish, since the phone does not take a cancel then.
  Future<void> _closeMicrophone() async {
    final _Listen? listen = _microphone;
    if (listen != null && listen.isClosing) return;

    _microphone = null;
    await _speech.cancel();
  }

  void _heard(_Listen listen, String words, bool isFinal) {
    if (!identical(_microphone, listen)) return;

    if (identical(_current, listen)) listen.onWords(words, isFinal);
    if (isFinal) _end(listen, listen.onDone);
  }

  void _heardError(SpeechRecognitionError error) {
    final _Listen? listen = _microphone;
    if (listen == null) return;

    _fail(listen, switch (error.errorMsg) {
      'error_no_match' || 'error_speech_timeout' => SpeechFailure.nothingHeard,
      'error_permission' => SpeechFailure.permissionDenied,
      _ => SpeechFailure.unavailable,
    });
  }

  /// Both platforms say that the microphone closed before they say why, so a
  /// closed microphone does not end the listen yet.
  void _heardStatus(String status) {
    final _Listen? listen = _microphone;
    if (listen == null || listen.isClosing) return;

    if (status == SpeechToText.notListeningStatus ||
        status == SpeechToText.doneStatus) {
      _awaitLastWords(listen);
    }
  }

  void _awaitLastWords(_Listen listen) {
    listen.lastWords = Timer(
      _lastWordsWithin,
      () => _end(listen, listen.onDone),
    );
  }

  void _fail(_Listen listen, SpeechFailure failure) =>
      _end(listen, () => listen.onFailure(failure));

  /// Ends [listen] and calls [report], unless the app already left it.
  void _end(_Listen listen, void Function() report) {
    listen.close();
    if (identical(_microphone, listen)) _microphone = null;
    if (!identical(_current, listen)) return;

    // Cleared first, so that [report] can start the next listen.
    _current = null;
    report();
  }
}

/// One call of [DeviceRecogniser.listen].
class _Listen {
  _Listen(this.onWords, this.onFailure, this.onDone);

  final SpeechWordsListener onWords;
  final void Function(SpeechFailure failure) onFailure;
  final void Function() onDone;

  final Completer<void> _closed = Completer<void>();

  /// Runs from the moment the microphone closes until the listen ends.
  Timer? lastWords;

  bool get isClosing => lastWords != null;

  /// Completes once the phone has nothing more to report.
  Future<void> get closed => _closed.future;

  void close() {
    lastWords?.cancel();
    if (!_closed.isCompleted) _closed.complete();
  }
}
