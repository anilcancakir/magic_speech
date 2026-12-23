import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:magic_speech/magic_speech.dart';

const String _localeId = 'en_US';
const Color _ink = Color(0xFF111827);
const Color _accent = Color(0xFF4F46E5);
const TextStyle _text = TextStyle(color: _ink, fontSize: 16);

void main() => runApp(const ExampleApp());

/// One button that dictates a sentence and shows it.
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
      home: const DictatePage(),
    );
  }
}

class DictatePage extends StatefulWidget {
  const DictatePage({super.key});

  @override
  State<DictatePage> createState() => _DictatePageState();
}

class _DictatePageState extends State<DictatePage> {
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
          : 'This phone does not recognise $_localeId on the device.';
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
        _output = failure.name;
      }),
      onDone: () => setState(() => _listening = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_supported)
              _Button(label: _listening ? 'Stop' : 'Dictate', onTap: _toggle),
            const SizedBox(height: 16),
            Text(_output, style: _text),
          ],
        ),
      ),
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
        child: Text(label, style: const TextStyle(color: Color(0xFFFFFFFF))),
      ),
    );
  }
}
