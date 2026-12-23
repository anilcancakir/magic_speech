import 'dart:io';

import 'package:dowel/dowel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/cli.dart';

/// Every `import`/`export` target declared by `lib/cli.dart` and the whole
/// `lib/src/cli/` tree, read off disk so a file added later is covered too.
Iterable<String> _cliTreeImportTargets() {
  final RegExp directive = RegExp(
    '''^\\s*(?:import|export)\\s+['"]([^'"]+)['"]''',
    multiLine: true,
  );
  final List<File> files = <File>[
    File('lib/cli.dart'),
    ...Directory('lib/src/cli')
        .listSync(recursive: true)
        .whereType<File>()
        .where((File file) => file.path.endsWith('.dart')),
  ];

  return files.expand(
    (File file) => directive
        .allMatches(file.readAsStringSync())
        .map((RegExpMatch match) => match.group(1)!),
  );
}

void main() {
  test('the provider contributes no commands', () {
    expect(MagicSpeechDowelProvider().commands(), isEmpty);
  });

  // The dowel dispatcher is a pure Dart process: one import that reaches the UI
  // toolkit, directly or through the runtime barrel, breaks every command.
  test('the CLI tree imports only dart: and the dowel barrel', () {
    for (final String target in _cliTreeImportTargets()) {
      final bool allowed =
          target.startsWith('dart:') ||
          target == 'package:dowel/dowel.dart' ||
          !target.contains(':');

      expect(allowed, isTrue, reason: target);
    }
  });

  test('install.yaml names both usage strings and writes neither', () {
    final InstallManifest manifest = ManifestParser.parseFile('install.yaml');

    expect(manifest.pluginName, 'magic_speech');
    expect(manifest.native.ios, isNull);
    expect(
      manifest.postInstall.message,
      allOf(
        contains('NSMicrophoneUsageDescription'),
        contains('NSSpeechRecognitionUsageDescription'),
      ),
    );
  });
}
