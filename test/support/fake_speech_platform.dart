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
  bool wakeSupported = true;
  bool permitted = true;
  String permission = 'granted';

  /// The method that fails with a platform error, null for none.
  String? broken;

  /// The code of that error. Android's channel sends `error` for whatever the
  /// Kotlin code threw.
  String errorCode = 'error';

  /// The methods this native half does not know, as one built before they came.
  final Set<String> unknown = <String>{};

  /// Whether a microphone was ever asked for while another one was open.
  bool overlapped = false;

  /// The listen or wake that holds the microphone.
  int? _open;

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

  /// The arguments of every wake, in order.
  List<Map<Object?, Object?>> get wakes => calls
      .where((MethodCall call) => call.method == 'wake')
      .map((MethodCall call) => call.arguments as Map<Object?, Object?>)
      .toList();

  int get lastWakeId => wakes.last['id']! as int;

  /// What every `wakeCommand` said, in order.
  List<bool> get wakeCommands => calls
      .where((MethodCall call) => call.method == 'wakeCommand')
      .map((MethodCall call) => (call.arguments as Map<Object?, Object?>)['on'])
      .cast<bool>()
      .toList();

  Future<Object?> _answer(MethodCall call) async {
    call.method == 'reset' ? resets++ : calls.add(call);
    if (call.method == 'listen' || call.method == 'wake') {
      if (_open != null) overlapped = true;
      _open = (call.arguments as Map<Object?, Object?>)['id']! as int;
    }

    await gates[call.method]?.future;
    if (unknown.contains(call.method)) throw MissingPluginException();
    if (call.method == broken) {
      if (call.method == 'listen' || call.method == 'wake') _open = null;
      throw PlatformException(code: errorCode);
    }
    if (call.method == 'cancel') _close(call.arguments as int);

    return switch (call.method) {
      'isSupported' => supported,
      'isWakeSupported' => wakeSupported,
      'hasPermission' => permitted,
      'prepare' => permission,
      _ => null,
    };
  }

  void _close(int id) {
    if (_open == id) _open = null;
  }

  /// Takes the native half away, as in an app built without it.
  void remove() => _messenger.setMockMethodCallHandler(_channel, null);

  /// Reports [words] for the listen [id], the last one unless given.
  Future<void> words(String words, {bool isFinal = false, int? id}) {
    if (isFinal) _close(id ?? lastId);

    return _report('words', <String, Object?>{
      'id': id ?? lastId,
      'words': words,
      'isFinal': isFinal,
    });
  }

  /// Reports [words] as the open phrase of [round] of the wake [id], the last
  /// one unless given.
  Future<void> phrase(
    String words, {
    int round = 1,
    bool closes = false,
    bool isFinal = false,
    int? id,
  }) {
    return _report('phrase', <String, Object?>{
      'id': id ?? lastWakeId,
      'round': round,
      'words': words,
      'closes': closes || isFinal,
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
    _close(id ?? lastId);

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
