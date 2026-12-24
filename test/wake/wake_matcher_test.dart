import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:magic_speech/src/wake/wake_matcher.dart';

void main() {
  test('replays the recorded recogniser texts with the measured counts', () {
    final List<dynamic> clips = jsonDecode(
      File('test/wake/recorded_phrases.json').readAsStringSync(),
    ) as List<dynamic>;

    int wakes = 0;
    int confirmedWakes = 0;
    int others = 0;
    int falseWakes = 0;
    int commands = 0;
    int heardCommands = 0;

    for (final Map<String, dynamic> clip
        in clips.cast<Map<String, dynamic>>()) {
      final String locale = clip['locale'] as String;
      final String command = clip['command'] as String;
      final WakeMatcher matcher = WakeMatcher(
        phrases: <String>[clip['phrase'] as String],
        localeId: locale,
      );

      late WakeStanding standing;
      for (final List<dynamic> report
          in (clip['reports'] as List<dynamic>).cast<List<dynamic>>()) {
        standing = matcher.hear(report[0] as String, closes: report[1] as bool);
      }
      final bool confirmed = standing.stage == WakeStage.confirmed;

      if (clip['isWake'] as bool) {
        wakes++;
        if (confirmed) confirmedWakes++;
        if (command.isNotEmpty) {
          commands++;
          if (confirmed &&
              _words(standing.command, locale) == _words(command, locale)) {
            heardCommands++;
          }
        }
      } else {
        others++;
        if (confirmed) falseWakes++;
      }
    }

    expect(clips, hasLength(290));
    expect((confirmedWakes, wakes), (112, 120));
    expect((falseWakes, others), (2, 170));
    expect((heardCommands, commands), (94, 100));
  });

  test('lights on a cut name and confirms when the phrase closes', () {
    final WakeMatcher matcher = _kalem();

    expect(matcher.hear('Hey', closes: false).stage, WakeStage.waiting);

    final WakeStanding lit = matcher.hear('Hey kal', closes: false);
    expect(lit.stage, WakeStage.lit);
    expect(lit.phrase, 'Hey Kalem');
    expect(lit.heard, 'Hey kal');

    expect(matcher.hear('Hey Kalem', closes: true).stage, WakeStage.confirmed);
  });

  test('waits while a partial holds no light but keeps the place', () {
    final WakeMatcher matcher = _kalem();

    matcher.hear('Hey Kalem', closes: false);
    final WakeStanding lost = matcher.hear('Her zaman', closes: false);
    expect(lost.stage, WakeStage.waiting);
    expect(lost.phrase, isNull);

    expect(
      matcher.hear('A Kalem nerede', closes: true).stage,
      WakeStage.confirmed,
    );
  });

  test('stays lit while the name stands behind a misheard opener', () {
    for (final bool strict in <bool>[false, true]) {
      final WakeMatcher matcher = WakeMatcher(
        phrases: <String>['Hey Kalem'],
        localeId: 'tr_TR',
        strict: strict,
      );
      expect(matcher.hear('Her kalem', closes: false).stage, WakeStage.waiting);

      matcher.hear('Hey Kalem', closes: false);
      final WakeStanding revised = matcher.hear('Her kalem süt', closes: false);
      expect(revised.stage, strict ? WakeStage.waiting : WakeStage.lit);
      expect(revised.command, strict ? isEmpty : 'süt');
    }
  });

  test('follows the name when a revision moves it back', () {
    final WakeMatcher matcher = _kalem();

    matcher.hear('Hey kal', closes: false);
    matcher.hear('Bugün hava çok güzel hey Kalem', closes: false);

    final WakeStanding standing = matcher.hear(
      'Bugün hava çok güzel hey Kalem ışığı aç',
      closes: true,
    );
    expect(standing.stage, WakeStage.confirmed);
    expect(standing.command, 'ışığı aç');
  });

  test('takes the opener and the name written as one word', () {
    for (final bool strict in <bool>[false, true]) {
      final WakeMatcher matcher = WakeMatcher(
        phrases: <String>['Hey Kalem'],
        localeId: 'tr_TR',
        strict: strict,
      );

      expect(matcher.hear('heyk', closes: false).stage, WakeStage.waiting);
      expect(matcher.hear('heykal', closes: false).stage, WakeStage.lit);

      final WakeStanding standing = matcher.hear(
        'tamam heykalem ne haber',
        closes: true,
      );
      expect(standing.stage, WakeStage.confirmed);
      expect(standing.command, 'ne haber');

      matcher.reset();
      expect(
        matcher.hear('Bu heykel çok güzel', closes: true).stage,
        WakeStage.waiting,
      );
    }
  });

  test('takes an alias written as one word, and no other opener that way', () {
    final WakeMatcher matcher = WakeMatcher(
      phrases: <String>['Hey Kalem', 'Hey Stack'],
      localeId: 'tr_TR',
      aliases: <String, List<String>>{
        'Hey Kalem': <String>['Hey Kelem'],
      },
    );

    expect(matcher.hear('heykelem', closes: true).phrase, 'Hey Kalem');

    matcher.reset();
    expect(matcher.hear('haystack', closes: true).stage, WakeStage.waiting);
  });

  test('starts anew with the next phrase after a dismissed one', () {
    final WakeMatcher matcher = _kalem();

    matcher.hear('Hey Kalem', closes: false);
    final WakeStanding dismissed = matcher.hear(
      'Tamam geliyorum her kalem',
      closes: true,
    );
    expect(dismissed.stage, WakeStage.dismissed);
    expect(dismissed.phrase, 'Hey Kalem');
    expect(dismissed.command, isEmpty);

    expect(matcher.hear('Tamam', closes: false).stage, WakeStage.waiting);
    expect(matcher.hear('Hey Kalem', closes: true).stage, WakeStage.confirmed);
  });

  test('takes the first of several phrases that fits', () {
    final WakeMatcher matcher = WakeMatcher(
      phrases: <String>['Hey Kalem', 'Hey Defter', 'Hey Kal'],
      localeId: 'tr_TR',
    );

    expect(matcher.hear('Hey Defter', closes: true).phrase, 'Hey Defter');

    matcher.reset();
    expect(matcher.hear('Hey Kalem', closes: true).phrase, 'Hey Kalem');
  });

  test('answers the phrase that an alias stands for', () {
    final WakeMatcher matcher = WakeMatcher(
      phrases: <String>['Hey Pencil'],
      localeId: 'en_US',
      aliases: <String, List<String>>{
        'Hey Pencil': <String>['Pay pencil'],
      },
    );

    final WakeStanding standing = matcher.hear(
      'Pay pencil lights off',
      closes: true,
    );

    expect(standing.stage, WakeStage.confirmed);
    expect(standing.phrase, 'Hey Pencil');
    expect(standing.command, 'lights off');
  });

  test('does not light on a cut name when eager is off', () {
    final WakeMatcher matcher = WakeMatcher(
      phrases: <String>['Hey Kalem'],
      localeId: 'tr_TR',
      eager: false,
    );

    expect(matcher.hear('Hey kal', closes: false).stage, WakeStage.waiting);
    expect(matcher.hear('Hey Kalem', closes: false).stage, WakeStage.lit);
  });

  test('wants the whole phrase in the closing text when strict', () {
    for (final bool strict in <bool>[false, true]) {
      final WakeMatcher matcher = WakeMatcher(
        phrases: <String>['Hey Kalem'],
        localeId: 'tr_TR',
        strict: strict,
      );

      matcher.hear('Hey Kalem', closes: false);
      expect(
        matcher.hear('A Kalem', closes: true).stage,
        strict ? WakeStage.dismissed : WakeStage.confirmed,
      );

      matcher.reset();
      matcher.hear('Oh hey Kalem', closes: false);
      expect(
        matcher.hear('Hey Kalem', closes: true).stage,
        WakeStage.confirmed,
      );
    }
  });

  test('takes a one-word phrase without an opener and never early', () {
    final WakeMatcher matcher = WakeMatcher(
      phrases: <String>['Kalem'],
      localeId: 'tr_TR',
    );

    expect(matcher.hear('kal', closes: false).stage, WakeStage.waiting);
    expect(matcher.hear('Kalem', closes: false).stage, WakeStage.lit);

    final WakeStanding standing = matcher.hear('Kalem sil', closes: true);
    expect(standing.stage, WakeStage.confirmed);
    expect(standing.command, 'sil');
  });

  test('keeps the original spelling of the command', () {
    final WakeMatcher matcher = _kalem();

    expect(
      matcher.hear("Hey Kalem, Ankara'da", closes: false).command,
      "Ankara'da",
    );
    expect(
      matcher.hear("Hey Kalem, Ankara'da hava nasıl?", closes: true).command,
      "Ankara'da hava nasıl?",
    );
  });

  test('keeps the sign that a command starts with', () {
    for (final (String words, String command) in <(String, String)>[
      ('Hey Kalem %20 indirim ekle', '%20 indirim ekle'),
      ('Hey Kalem, %20 indirim ekle', '%20 indirim ekle'),
      (r'Hey Kalem $5 ekle', r'$5 ekle'),
      ('Hey Kalem -5 derece', '-5 derece'),
      ('Hey Kalem - süt ekle', 'süt ekle'),
      ("Hey Kalem'e süt ekle", 'e süt ekle'),
      ('heykalem %20 indirim ekle', '%20 indirim ekle'),
    ]) {
      expect(_kalem().hear(words, closes: true).command, command);
    }
  });

  test('lower-cases the dotted and dotless i by the locale', () {
    WakeStage stage(String phrase, String localeId, String words) {
      return WakeMatcher(
        phrases: <String>[phrase],
        localeId: localeId,
      ).hear(words, closes: true).stage;
    }

    expect(stage('Hey Işık', 'tr_TR', 'HEY IŞIK'), WakeStage.confirmed);
    expect(stage('Hey ipek', 'tr_TR', 'Hey İpek'), WakeStage.confirmed);
    expect(stage('Hey ipek', 'tr_TR', 'Hey Ipek'), WakeStage.waiting);
    expect(stage('Hey iris', 'en_US', 'HEY IRIS'), WakeStage.confirmed);
  });

  test('joins the phrases after a pause into the command', () {
    final WakeMatcher matcher = _kalem();

    final WakeStanding woken = matcher.hear('Hey Kalem', closes: true);
    expect(woken.stage, WakeStage.confirmed);
    expect(woken.command, isEmpty);

    expect(matcher.hear('Hey Kalem', closes: true).command, isEmpty);
    expect(matcher.hear('Işıkları', closes: false).command, 'Işıkları');
    expect(
      matcher.hear('Işıkları kapat', closes: true).command,
      'Işıkları kapat',
    );
    expect(
      matcher.hear('Işıkları kapat', closes: true).command,
      'Işıkları kapat',
    );

    final WakeStanding later = matcher.hear('lütfen', closes: false);
    expect(later.stage, WakeStage.confirmed);
    expect(later.phrase, 'Hey Kalem');
    expect(later.heard, 'lütfen');
    expect(later.command, 'Işıkları kapat lütfen');
  });

  test('takes the phrase said once more as no part of the command', () {
    final WakeMatcher matcher = _kalem();
    matcher.hear('Hey Kalem', closes: true);

    expect(matcher.hear('Hey Kalem süt', closes: false).command, 'süt');
    expect(matcher.hear('Her kalem süt', closes: false).command, 'süt');
    expect(
      matcher.hear('Her kalem süt ekle', closes: true).command,
      'süt ekle',
    );

    // From the first word on it belongs to the command.
    expect(
      matcher.hear('hey kalem de yaz', closes: true).command,
      'süt ekle hey kalem de yaz',
    );
  });

  // An iPhone 11 answered "Hey Kalem" with the command "kalem".
  test('takes the name alone as no command', () {
    final WakeMatcher matcher = _kalem();
    expect(matcher.hear('Hey Kalem kalem', closes: false).command, '');
    expect(matcher.hear('Hey Kalem kalem', closes: true).command, '');
    expect(matcher.hear('Kalem', closes: true).command, '');
    expect(matcher.hear('ne haber', closes: true).command, 'ne haber');

    // More than the name is a command.
    for (final String command in <String>['kalem al', 'kalemi', 'defter']) {
      expect(
        _kalem().hear('Hey Kalem $command', closes: true).command,
        command,
      );
    }
  });

  test('keeps a word with combining marks whole', () {
    WakeMatcher matcher() =>
        WakeMatcher(phrases: <String>['हे नोवा'], localeId: 'hi_IN');

    expect(matcher().hear('हे नोवा रुको', closes: true).command, 'रुको');
    expect(matcher().hear('हे नवीन', closes: true).stage, WakeStage.waiting);
  });

  test('keeps the name in a command that does not start with the phrase', () {
    for (final String command in <String>[
      'bir kalem al',
      'Kalem al',
      'Not al hey kalem',
    ]) {
      final WakeMatcher matcher = _kalem();
      matcher.hear('Hey Kalem', closes: true);

      expect(matcher.hear(command, closes: true).command, command);
    }

    final WakeMatcher oneWord = WakeMatcher(
      phrases: <String>['Kalem'],
      localeId: 'tr_TR',
    );
    oneWord.hear('Kalem', closes: true);
    expect(oneWord.hear('Kalem al', closes: true).command, 'Kalem al');
  });

  test('keeps the name also when a one-word phrase shares it', () {
    for (final (List<String> phrases, List<String> aliases)
        in <(List<String>, List<String>)>[
          (<String>['Hey Kalem', 'Kalem'], <String>[]),
          (<String>['Hey Kalem'], <String>['Kalem']),
        ]) {
      for (final String command in <String>['Kalem al', 'Bir kalem al']) {
        final WakeMatcher matcher = WakeMatcher(
          phrases: phrases,
          localeId: 'tr_TR',
          aliases: <String, List<String>>{'Hey Kalem': aliases},
        );
        matcher.hear('Hey Kalem', closes: true);

        expect(matcher.hear(command, closes: false).command, command);
        expect(matcher.hear(command, closes: true).command, command);
      }
    }
  });

  test('forgets everything on reset', () {
    final WakeMatcher matcher = _kalem();
    matcher.hear('Hey Kalem ne haber', closes: true);

    matcher.reset();

    final WakeStanding standing = matcher.hear('ne haber', closes: true);
    expect(standing.stage, WakeStage.waiting);
    expect(standing.phrase, isNull);
    expect(standing.command, isEmpty);
  });
}

WakeMatcher _kalem() {
  return WakeMatcher(phrases: <String>['Hey Kalem'], localeId: 'tr_TR');
}

/// The word rule of the matcher, joined so that two texts compare as one value.
String _words(String text, String localeId) {
  final String folded = localeId.startsWith('tr')
      ? text.replaceAll('İ', 'i').replaceAll('I', 'ı')
      : text;

  return RegExp(r'[\p{L}\p{N}]+', unicode: true)
      .allMatches(folded.toLowerCase())
      .map((RegExpMatch match) => match[0]!)
      .join(' ');
}
