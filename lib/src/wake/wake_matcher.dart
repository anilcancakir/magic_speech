import 'package:flutter/foundation.dart' show immutable;

/// Where a wake call stands after a report.
enum WakeStage {
  /// The current text holds no wake phrase.
  waiting,

  /// The current partial holds a wake phrase; the close of the phrase decides.
  lit,

  /// The phrase closed and the wake phrase stood. Stays until
  /// [WakeMatcher.reset].
  confirmed,

  /// The phrase closed without what had lit. The next report starts anew.
  dismissed,
}

/// The answer to one report of the recogniser.
@immutable
class WakeStanding {
  /// A standing as [WakeMatcher.hear] answers it.
  const WakeStanding({
    required this.stage,
    required this.heard,
    this.phrase,
    this.command = '',
  });

  /// Where the call stands.
  final WakeStage stage;

  /// The entry of `phrases` that fits, also when an alias matched; null while
  /// [WakeStage.waiting].
  final String? phrase;

  /// The text of the report.
  final String heard;

  /// The words after the wake phrase so far, in their original spelling; empty
  /// while [WakeStage.waiting] and [WakeStage.dismissed].
  final String command;
}

/// Finds a wake phrase in the texts of a speech recogniser.
///
/// The recogniser sends growing partial texts for each spoken phrase and then
/// closes it. A phrase lights on a partial, stays lit while the name stands
/// where it was, and only the closing text confirms it, by the same rule. It
/// holds no timer, so the same reports always lead to the same answers.
class WakeMatcher {
  /// A matcher for [phrases] spoken in [localeId], such as `tr_TR`.
  ///
  /// The last word of a phrase is its name, the words before it are its opener,
  /// and an opener `hey` also takes what recognisers write for it. [aliases]
  /// gives a phrase its other whole spellings. With [eager], the first three or
  /// more letters of the name light a phrase that has an opener. With [strict],
  /// the closing text has to hold the whole phrase, opener included. Of several
  /// phrases, the first in the list that fits wins.
  WakeMatcher({
    required List<String> phrases,
    required String localeId,
    Map<String, List<String>> aliases = const <String, List<String>>{},
    this._eager = true,
    this._strict = false,
  }) : _isTurkish = localeId.toLowerCase().startsWith('tr') {
    for (final String phrase in phrases) {
      for (final String spelling in <String>[phrase, ...?aliases[phrase]]) {
        final List<String> words = <String>[
          for (final _Word word in _wordsOf(spelling)) word.text,
        ];
        _spellings.add(
          _Spelling(
            phrase: phrase,
            opener: words.sublist(0, words.length - 1),
            name: words.last,
          ),
        );
      }
    }
  }

  /// Marks belong to the letter before them, as the vowel signs of Hindi do.
  static final RegExp _word = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);

  /// What is written right before a word and belongs to it, as in "%20".
  static final RegExp _sign = RegExp(r'(?<=[\s.,;:!?…])[^\s.,;:!?…]+$');

  static const Set<String> _heyAsHeard = <String>{
    'hey',
    'hay',
    'ey',
    'he',
    'hei',
  };

  final bool _isTurkish;
  final bool _eager;
  final bool _strict;
  final List<_Spelling> _spellings = <_Spelling>[];

  /// Where the name stood when the open phrase last lit, and for which phrase. A
  /// revision may put words before it.
  _Place? _lit;

  String? _confirmed;

  /// The command up to the last closed phrase.
  String _command = '';

  /// The text of the phrase closed last.
  String? _closedText;

  /// Takes one report and answers where the call stands after it.
  ///
  /// [words] is the whole text of the open phrase, and [closes] says that no
  /// later report revises it.
  WakeStanding hear(String words, {required bool closes}) {
    final WakeStanding standing = _confirmed == null
        ? _match(words, closes: closes)
        : _follow(words, closes: closes);
    if (closes) _closedText = words;

    return standing;
  }

  /// Forgets everything, for the next round.
  void reset() {
    _lit = null;
    _confirmed = null;
    _command = '';
    _closedText = null;
  }

  WakeStanding _match(String text, {required bool closes}) {
    final List<_Word> found = _found(text);
    final _Place? at = _phraseIn(found, closes: closes);
    final String? lit = _lit?.spelling.phrase;
    if (closes) _lit = null;

    if (at == null) {
      return closes && lit != null
          ? WakeStanding(stage: WakeStage.dismissed, heard: text, phrase: lit)
          : WakeStanding(stage: WakeStage.waiting, heard: text);
    }

    final String command = _withoutName(
      _textAfter(text, found, at.place),
      phrase: at.spelling.phrase,
    );
    if (closes) {
      _confirmed = at.spelling.phrase;
      _command = command;
    }

    return WakeStanding(
      stage: closes ? WakeStage.confirmed : WakeStage.lit,
      heard: text,
      phrase: at.spelling.phrase,
      command: command,
    );
  }

  /// Where the open phrase holds a wake phrase, if it does. A partial may light
  /// one, and a closing text needs the whole name.
  _Place? _phraseIn(List<_Word> found, {required bool closes}) {
    final _Place? light = _lightIn(found);
    if (light != null) {
      _lit = light;
      if (!closes) return light;
    }

    final int? lit = _lit?.place;
    if (lit == null) return null;

    // A recogniser that revises its text may drop one word before the name,
    // which moves the name one place forward.
    final List<int> places = <int>[lit, if (!_strict) lit - 1];
    for (final _Spelling spelling in _spellings) {
      for (final int place in places) {
        if (_standsAt(spelling, found, place)) {
          return (spelling: spelling, place: place);
        }
      }
    }

    return null;
  }

  WakeStanding _follow(String text, {required bool closes}) {
    // A recogniser may close the same phrase twice.
    final bool isRepeat = closes && text == _closedText;
    final String words = _command.isEmpty
        ? _withoutName(
            _withoutPhrase(text, closes: closes),
            phrase: _confirmed!,
          )
        : text.trim();
    final String command = <String>[
      _command,
      if (!isRepeat) words,
    ].where((String part) => part.isNotEmpty).join(' ');
    if (closes) _command = command;

    return WakeStanding(
      stage: WakeStage.confirmed,
      heard: text,
      phrase: _confirmed,
      command: command,
    );
  }

  /// [text] without the wake phrase it starts with: who saw no answer to the
  /// phrase alone says it once more. A name without an opener may be the first
  /// word of the command, so it stays.
  String _withoutPhrase(String text, {required bool closes}) {
    final List<_Word> found = _found(text);
    final _Place? at = _phraseIn(found, closes: closes);
    final int openerLength = _lit?.spelling.opener.length ?? 0;
    if (closes) _lit = null;

    if (at == null || openerLength == 0 || at.place > openerLength) {
      return text.trim();
    }

    return _textAfter(text, found, at.place);
  }

  /// [command], or nothing when it is only the name of [phrase]: a recogniser
  /// may write the name twice. A name without an opener stays, as above.
  String _withoutName(String command, {required String phrase}) {
    final List<_Word> words = _wordsOf(command);
    final bool isName =
        words.length == 1 &&
        _spellings.any(
          (_Spelling spelling) =>
              spelling.phrase == phrase &&
              spelling.opener.isNotEmpty &&
              spelling.name == words.single.text,
        );

    return isName ? '' : command;
  }

  List<_Word> _found(String text) => <_Word>[
    for (final _Word word in _wordsOf(text)) ..._apart(word),
  ];

  _Place? _lightIn(List<_Word> found) {
    for (final _Spelling spelling in _spellings) {
      for (int place = 0; place < found.length; place++) {
        if (!_hasOpenerBefore(spelling, found, place)) continue;

        if (_isLitBy(spelling, found[place].text)) {
          return (spelling: spelling, place: place);
        }
      }
    }

    return null;
  }

  /// Whether [word] starts with the name or, when eager, is the start of it.
  bool _isLitBy(_Spelling spelling, String word) {
    final bool isCutName =
        _eager &&
        spelling.opener.isNotEmpty &&
        word.length >= 3 &&
        spelling.name.startsWith(word);

    return isCutName || word.startsWith(spelling.name);
  }

  /// [word] as the opener and the name it holds, or as it is.
  ///
  /// Android's recogniser may write "heykalem". Only the opener itself is taken
  /// off: with what else is heard as "hey", "haystack" would be "Hey Stack".
  List<_Word> _apart(_Word word) {
    for (final _Spelling spelling in _spellings) {
      final String? opener = spelling.opener.lastOrNull;
      if (opener == null || !word.text.startsWith(opener)) continue;

      final String name = word.text.substring(opener.length);
      if (!_isLitBy(spelling, name)) continue;

      return <_Word>[
        (text: opener, start: word.start),
        (text: name, start: word.start + opener.length),
      ];
    }

    return <_Word>[word];
  }

  bool _standsAt(_Spelling spelling, List<_Word> found, int place) {
    if (place < 0 || place >= found.length) return false;
    if (!found[place].text.startsWith(spelling.name)) return false;
    if (_strict) return _hasOpenerBefore(spelling, found, place);

    // A longer word before the name is part of a sentence, not a misheard
    // opener.
    return place == 0 ||
        spelling.opener.isEmpty ||
        found[place - 1].text.length <= spelling.opener.last.length;
  }

  bool _hasOpenerBefore(_Spelling spelling, List<_Word> found, int place) {
    final int start = place - spelling.opener.length;
    if (start < 0) return false;

    for (int index = 0; index < spelling.opener.length; index++) {
      final String wanted = spelling.opener[index];
      final String word = found[start + index].text;
      final bool fits = wanted == 'hey'
          ? _heyAsHeard.contains(word)
          : word == wanted;
      if (!fits) return false;
    }

    return true;
  }

  String _textAfter(String text, List<_Word> found, int place) {
    if (place + 1 >= found.length) return '';

    final int start = found[place + 1].start;
    final String before = text.substring(found[place].start, start);

    return '${_sign.stringMatch(before) ?? ''}${text.substring(start)}'.trim();
  }

  List<_Word> _wordsOf(String text) {
    return <_Word>[
      for (final RegExpMatch match in _word.allMatches(text))
        (text: _lowerCase(match[0]!), start: match.start),
    ];
  }

  String _lowerCase(String word) {
    if (!_isTurkish) return word.toLowerCase();

    return word.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();
  }
}

/// A word as compared, and where it starts in the text it came from.
typedef _Word = ({String text, int start});

/// Which phrase was found, and the place of its name among the words.
typedef _Place = ({_Spelling spelling, int place});

/// One way to say a phrase, as the words compared.
@immutable
class _Spelling {
  const _Spelling({
    required this.phrase,
    required this.opener,
    required this.name,
  });

  final String phrase;
  final List<String> opener;
  final String name;
}
