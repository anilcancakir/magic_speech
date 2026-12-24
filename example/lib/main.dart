import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:magic_speech/magic_speech.dart';

const String _localeId = 'en_US';
const String _phrase = 'Hey Nova';
const Color _paper = Color(0xFFFFFFFF);
const Color _ink = Color(0xFF111827);
const Color _accent = Color(0xFF4F46E5);
const TextStyle _text = TextStyle(color: _ink, fontSize: 16);

void main() => runApp(const ExampleApp());

/// A button that dictates a sentence, and a wake phrase for hands-free talk.
class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'magic_speech example',
      color: _accent,
      textStyle: _text,
      pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        );
      },
      home: const SpeechPage(),
    );
  }
}

class SpeechPage extends StatelessWidget {
  const SpeechPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: _paper,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [DictationSection(), SizedBox(height: 32), WakeSection()],
          ),
        ),
      ),
    );
  }
}

/// Push to talk: `Speech.listen` writes what it hears.
class DictationSection extends StatefulWidget {
  const DictationSection({super.key});

  @override
  State<DictationSection> createState() => _DictationSectionState();
}

class _DictationSectionState extends State<DictationSection> {
  bool _supported = false;
  bool _listening = false;
  String _output = 'Checking the phone.';

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  @override
  void dispose() {
    unawaited(Speech.cancel());
    super.dispose();
  }

  Future<void> _check() async {
    final bool supported = await Speech.isSupported(_localeId);
    if (!mounted) return;

    setState(() {
      _supported = supported;
      _output = supported
          ? 'Nothing heard yet.'
          : 'This device does not recognise $_localeId by itself.';
    });
  }

  Future<void> _toggle() async {
    if (_listening) return Speech.stop();

    setState(() => _listening = true);
    await Speech.listen(
      localeId: _localeId,
      onWords: (String words, bool isFinal) => setState(() => _output = words),
      onFailure: (SpeechFailure failure) => setState(() {
        _listening = false;
        _supported = failure != SpeechFailure.unavailable;
        _output = failure.name;
      }),
      onDone: () => setState(() => _listening = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_supported)
          _Button(label: _listening ? 'Stop' : 'Dictate', onTap: _toggle),
        const SizedBox(height: 16),
        Text(_output, style: _text),
      ],
    );
  }
}

/// Hands-free: `Speech.wake` waits for the phrase and hands over the command.
class WakeSection extends StatefulWidget {
  const WakeSection({super.key});

  @override
  State<WakeSection> createState() => _WakeSectionState();
}

class _WakeSectionState extends State<WakeSection> {
  bool _supported = false;
  bool _starting = false;
  WakeListen? _wake;
  String _words = '';
  String _command = 'none';
  String _note = 'Checking the phone.';

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  @override
  void dispose() {
    unawaited(_wake?.stop());
    super.dispose();
  }

  void _update(VoidCallback change) {
    if (mounted) setState(change);
  }

  Future<void> _check() async {
    final bool supported = await Speech.isWakeSupported(_localeId);
    _update(() {
      _supported = supported;
      _note = supported
          ? 'Say "$_phrase" and then a command.'
          : 'This device cannot wait for a phrase in $_localeId.';
    });
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _note = 'Say "$_phrase" and then a command.';
    });

    final WakeListen wake = await Speech.wake(
      phrases: <String>[_phrase],
      localeId: _localeId,
      onWake: (WakeMatch match) => _update(() => _words = ''),
      onWords: (String words) => _update(() => _words = words),
      onCommand: (WakeCommand command) => _update(() {
        _command = command.words.isEmpty ? 'the phrase alone' : command.words;
      }),
      onFailure: (SpeechFailure failure) => _update(() {
        _wake = null;
        _supported = failure != SpeechFailure.unavailable;
        _note = failure.name;
      }),
    );
    // The screen may have gone while the microphone was opening.
    if (!mounted) return wake.stop();

    setState(() {
      _starting = false;
      _wake = wake.state.value == WakeState.ended ? null : wake;
    });
  }

  Future<void> _stop() async {
    final WakeListen? wake = _wake;
    setState(() => _wake = null);
    await wake?.stop();
  }

  @override
  Widget build(BuildContext context) {
    final WakeListen? wake = _wake;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_supported && !_starting)
          _Button(
            label: wake == null ? 'Start waiting' : 'Stop waiting',
            onTap: wake == null ? _start : _stop,
          ),
        const SizedBox(height: 16),
        Text(_note, style: _text),
        if (wake != null)
          ValueListenableBuilder<WakeState>(
            valueListenable: wake.state,
            // The words count only while a call is under way: a call that is
            // cut off has no callback of its own.
            builder: (context, state, _) => Text(
              state == WakeState.woken
                  ? 'State: woken. Words so far: $_words'
                  : 'State: ${state.name}',
              style: _text,
            ),
          ),
        Text('Last command: $_command', style: _text),
      ],
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        color: _accent,
        child: Text(label, style: const TextStyle(color: _paper)),
      ),
    );
  }
}
