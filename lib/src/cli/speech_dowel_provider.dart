import 'package:dowel/dowel.dart';

/// The dowel provider for Magic Speech.
///
/// Contributes no commands. It exists because dowel `plugin:install` resolves
/// a plugin through `package:magic_speech/cli.dart` and registers the class
/// named `<PascalCase package>DowelProvider` from it.
class MagicSpeechDowelProvider extends DowelServiceProvider {
  @override
  String get providerName => 'magic_speech';

  @override
  List<DowelCommand> commands() => <DowelCommand>[];
}
