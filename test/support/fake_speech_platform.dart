import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text_platform_interface/speech_to_text_platform_interface.dart';

/// The native half of `speech_to_text`, reporting in the order its Android and
/// iOS code does.
class FakeSpeechPlatform extends SpeechToTextPlatform {
  /// What the phone was asked to do, in order.
  final List<String> calls = <String>[];

  /// The options of every listen, in order.
  final List<SpeechListenOptions> listens = <SpeechListenOptions>[];

  bool permitted = true;
  bool initialises = true;

  /// The error code `initialize` fails with, null for an answer.
  String? initialiseError;

  /// Whether a listen opens the microphone.
  bool starts = true;

  /// Whether a listen is refused with a platform error.
  bool refuses = false;

  /// Holds the answer of an initialise or a listen until it completes.
  Completer<void>? gate;

  bool _listening = false;

  @override
  Future<bool> hasPermission() async {
    calls.add('hasPermission');

    return permitted;
  }

  @override
  Future<bool> initialize({
    dynamic debugLogging = false,
    List<SpeechConfigOption>? options,
  }) async {
    calls.add('initialize');
    await gate?.future;
    if (initialiseError case final String code) {
      throw PlatformException(code: code);
    }

    return initialises;
  }

  @override
  Future<bool> listen({
    String? localeId,
    dynamic partialResults = true,
    dynamic onDevice = false,
    int listenMode = 0,
    dynamic sampleRate = 0,
    SpeechListenOptions? options,
  }) async {
    calls.add('listen');
    listens.add(options!);
    if (refuses) throw PlatformException(code: 'noRecognizerError');

    // Android and iOS answer false and report nothing while another listen
    // holds the microphone.
    if (!starts || _listening) return false;

    _listening = true;
    onStatus!('listening');
    await gate?.future;

    return true;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    close();
  }

  @override
  Future<void> cancel() async {
    calls.add('cancel');
    close();
  }

  /// The microphone closes; [noResult] when no words had been reported.
  void close({bool noResult = true}) {
    if (!_listening) return;

    _listening = false;
    onStatus!('notListening');
    onStatus!(noResult ? 'doneNoResult' : 'done');
  }

  /// Reports [words] as heard so far, or as the final result.
  void words(String words, {bool isFinal = false}) {
    onTextRecognition!(
      jsonEncode(<String, Object>{
        'alternates': <Object>[
          <String, Object>{'recognizedWords': words, 'confidence': 0.9},
        ],
        'resultType':
            (isFinal ? ResultType.finalResult : ResultType.partial).value,
      }),
    );
  }

  /// Both native halves report that a listen is done before they say why.
  void error(String code) {
    close();
    onError!(jsonEncode(<String, Object>{'errorMsg': code, 'permanent': true}));
  }
}
