import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/magic_speech.dart';

void main() {
  test('carries the built-in values', () {
    const WakeOptions options = WakeOptions();

    expect(options.silence, const Duration(milliseconds: 700));
    expect(options.commandWithin, const Duration(seconds: 4));
    expect(options.commandFor, const Duration(seconds: 20));
    expect(options.eager, isTrue);
    expect(options.strict, isFalse);
    expect(options.aliases, isEmpty);
  });

  test('is equal by value, the aliases included', () {
    WakeOptions withAliases(List<String> spellings) =>
        WakeOptions(aliases: <String, List<String>>{'Hey Kalem': spellings});

    final WakeOptions options = withAliases(<String>['Ey Kalem']);
    expect(options, withAliases(<String>['Ey Kalem']));
    expect(options.hashCode, withAliases(<String>['Ey Kalem']).hashCode);

    for (final WakeOptions other in <WakeOptions>[
      const WakeOptions(),
      withAliases(<String>['Hay Kalem']),
      const WakeOptions(
        aliases: <String, List<String>>{
          'Kalem': <String>['Ey Kalem'],
        },
      ),
    ]) {
      expect(options, isNot(other));
    }
  });

  for (final (String field, WakeOptions other) in <(String, WakeOptions)>[
    ('silence', const WakeOptions(silence: Duration(seconds: 1))),
    ('commandWithin', const WakeOptions(commandWithin: Duration(seconds: 1))),
    ('commandFor', const WakeOptions(commandFor: Duration(seconds: 1))),
    ('eager', const WakeOptions(eager: false)),
    ('strict', const WakeOptions(strict: true)),
  ]) {
    test('differs by $field', () => expect(other, isNot(const WakeOptions())));
  }

  test('a match and a command are equal by value', () {
    WakeMatch match(String heard) =>
        WakeMatch(phrase: 'Hey Kalem', heard: heard);
    WakeCommand command(String words) =>
        WakeCommand(phrase: 'Hey Kalem', words: words);

    expect(match('Hey kal'), match('Hey kal'));
    expect(match('Hey kal').hashCode, match('Hey kal').hashCode);
    expect(match('Hey kal'), isNot(match('Hey Kalem')));
    expect(command('sil'), command('sil'));
    expect(command('sil').hashCode, command('sil').hashCode);
    expect(command('sil'), isNot(command('')));
  });
}
