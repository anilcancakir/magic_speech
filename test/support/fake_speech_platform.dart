import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The native half on the `magic_speech` channel: answers the calls and reports
/// about a listen the way the Kotlin and Swift code does.
class FakeSpeechPlatform {
  FakeSpeechPlatform(this._messenger) {
    _messenger.setMockMethodCallHandler(_channel, _answer);
  }

  static const MethodChannel _channel = MethodChannel('magic_speech');

  final TestDefaultBinaryMessenger _messenger;

  /// Every call that reached the platform, in order, [resets] left out.
  final List<MethodCall> calls = <MethodCall>[];

  /// How often a Dart side introduced itself, which closes an open listen.
  int resets = 0;

  bool supported = true;
  bool permitted = true;
  String permission = 'granted';

  /// The method that fails with a platform error, null for none.
  String? broken;

  /// The code of that error. Android's channel sends `error` for whatever the
  /// Kotlin code threw.
  String errorCode = 'error';

  /// Holds the answer to a method until its completer completes.
  final Map<String, Completer<void>> gates = <String, Completer<void>>{};

  List<String> get methods =>
      calls.map((MethodCall call) => call.method).toList();

  /// The arguments of every listen, in order.
  List<Map<Object?, Object?>> get listens => calls
      .where((MethodCall call) => call.method == 'listen')
      .map((MethodCall call) => call.arguments as Map<Object?, Object?>)
      .toList();

  int get lastId => listens.last['id']! as int;

  Future<Object?> _answer(MethodCall call) async {
    call.method == 'reset' ? resets++ : calls.add(call);
    await gates[call.method]?.future;
    if (call.method == broken) throw PlatformException(code: errorCode);

    return switch (call.method) {
      'isSupported' => supported,
      'hasPermission' => permitted,
      'prepare' => permission,
      _ => null,
    };
  }

  /// Takes the native half away, as in an app built without it.
  void remove() => _messenger.setMockMethodCallHandler(_channel, null);

  /// Reports [words] for the listen [id], the last one unless given.
  Future<void> words(String words, {bool isFinal = false, int? id}) {
    return _report('words', <String, Object?>{
      'id': id ?? lastId,
      'words': words,
      'isFinal': isFinal,
    });
  }

  /// Reports how loud the microphone of the listen [id] is, the last one unless
  /// given.
  Future<void> level(double level, {int? id}) {
    return _report('level', <String, Object?>{
      'id': id ?? lastId,
      'level': level,
    });
  }

  /// Reports the end of the listen [id], the last one unless given. No
  /// [failure] is a microphone that closed: silence, a call, no match.
  Future<void> end({String? failure, int? id}) {
    return _report('end', <String, Object?>{
      'id': id ?? lastId,
      'failure': failure,
    });
  }

  Future<void> _report(String method, Map<String, Object?> arguments) async {
    await _messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall(method, arguments)),
      null,
    );
  }
}
