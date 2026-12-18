import '../core/utils/lrc_parser.dart';
import 'romanizer.dart';

/// What a pasted line is, on the Sort lines page.
enum LineRole {
  lyrics('Lyrics'),
  romaji('Romaji'),
  translation('Translation'),
  skip('Skip');

  const LineRole(this.label);

  final String label;

  /// The next role, for a tap on the label.
  LineRole get next => values[(index + 1) % values.length];
}

/// One pasted line with words: its text and the verse it's in (verses are
/// split by blank lines).
typedef PastedLine = ({String text, int verse});

/// The lines of [text] with words, numbered by verse.
List<PastedLine> pastedLines(String text) => [
  for (final (verse, lines) in lyricVerses(text).indexed)
    for (final line in lines) (text: line, verse: verse),
];

/// Section names lyric sites put between verses: "[Chorus]", "(Verse 2)",
/// "Bridge:", "Romaji", ...
final _heading = RegExp(
  r'^(?:\[[^\]]*\]|\([^)]*\)|'
  r'(?:intro|outro|verse|pre-?chorus|chorus|bridge|hook|refrain|interlude|'
  r'romaji|romanization|kanji|original|english|translation|lyrics)'
  r'\b[^a-z]*:?)$',
  caseSensitive: false,
);

/// A guess at each line's role: words in another script are lyrics, lines
/// reading as romaji are romaji, section names are skipped, and other lines
/// in Latin letters are a translation. A Latin line said twice in a row
/// (an English line and its "romaji") is the lyrics, then the romaji.
/// Latin lines before the first lyrics (a title, an artist) are skipped,
/// unless no line reads as lyrics: then all of them but headings are.
List<LineRole> guessRoles(List<PastedLine> lines) {
  final roles = <LineRole>[];
  var seenLyrics = false;
  for (var i = 0; i < lines.length; i++) {
    final text = lines[i].text.trim();
    final LineRole role;
    if (_heading.hasMatch(text)) {
      role = LineRole.skip;
    } else if (hasForeignScript([text])) {
      role = LineRole.lyrics;
    } else if (i > 0 &&
        roles.last == LineRole.lyrics &&
        lines[i - 1].text.trim().toLowerCase() == text.toLowerCase()) {
      role = LineRole.romaji;
    } else if (i + 1 < lines.length &&
        lines[i + 1].text.trim().toLowerCase() == text.toLowerCase()) {
      role = LineRole.lyrics;
    } else if (!seenLyrics) {
      role = LineRole.skip;
    } else if (looksLikeRomajiLine(text) || _romanizedKorean(lines, roles, i)) {
      role = LineRole.romaji;
    } else {
      role = LineRole.translation;
    }
    if (role == LineRole.lyrics) seenLyrics = true;
    roles.add(role);
  }
  // No lyrics found at all (say, lyrics all in English): every line but
  // a section name is the lyrics, rather than every line skipped.
  if (!seenLyrics) {
    return [
      for (final line in lines)
        _heading.hasMatch(line.text.trim()) ? LineRole.skip : LineRole.lyrics,
    ];
  }
  return roles;
}

final _hangul = RegExp(r'[\uAC00-\uD7A3\u1100-\u11FF\u3130-\u318F]');

/// Line [i] in Latin letters right under a Korean line, with another
/// Latin line after it: Korean in Latin letters, then the translation.
/// (Korean in Latin letters doesn't read as romaji syllables.)
bool _romanizedKorean(List<PastedLine> lines, List<LineRole> roles, int i) {
  if (i == 0 || i + 1 >= lines.length || roles.last != LineRole.lyrics) {
    return false;
  }
  final next = lines[i + 1].text.trim();
  return _hangul.hasMatch(lines[i - 1].text) &&
      !hasForeignScript([next]) &&
      !_heading.hasMatch(next);
}

/// Whether pasted [text] looks like lyrics with romaji or a translation
/// mixed in, worth sorting: plain lyrics in another script with several
/// romaji lines, or a translation for half the lines or more.
bool looksMixed(String text) {
  if (parseLrc(text).isNotEmpty) return false;
  final roles = guessRoles(pastedLines(text));
  final lyrics = roles.where((r) => r == LineRole.lyrics).length;
  final romaji = roles.where((r) => r == LineRole.romaji).length;
  final translation = roles.where((r) => r == LineRole.translation).length;
  if (_alternates(roles)) return false;
  return lyrics > 0 && (romaji >= 2 || translation * 2 >= lyrics);
}

/// Whether [text] is kept the way sorted lyrics are: each line followed by
/// its translation, unsynced. Nothing to sort then, and the translation
/// lines belong to the line above (for syncing, or taking them out).
bool looksSorted(String text) =>
    parseLrc(text).isEmpty && _alternates(guessRoles(pastedLines(text)));

bool _alternates(List<LineRole> roles) {
  final kept = [
    for (final role in roles)
      if (role != LineRole.skip) role,
  ];
  return kept.isNotEmpty &&
      kept.length.isEven &&
      kept.indexed.every(
        (e) => e.$2 == (e.$1.isEven ? LineRole.lyrics : LineRole.translation),
      );
}

/// The sorted lines: the lyrics (alternating with the translation when
/// there is one), each line's romaji, and the line numbers (from 1) where
/// the romaji or translation didn't line up with the lyrics above them.
typedef SortedLines = ({
  String lyrics,
  Map<String, String> romaji,
  bool translated,
  List<int> check,
  List<({String line, String? romaji, String? translation})> preview,
});

/// Pairs the romaji and translation lines with the lyrics they belong to.
///
/// Lines go in runs of one role (blank lines don't break a run). Each run
/// of lyrics owns the romaji and translation runs after it, up to the next
/// lyrics: line by line when the runs are as long, which covers both a
/// line-by-line layout (one each) and blocks (a verse in kanji, then the
/// same verse in romaji). A shorter run pairs with the lyric lines closest
/// above it, and is listed in [SortedLines.check].
SortedLines sortLines(List<PastedLine> lines, List<LineRole> roles) {
  final romajiOf = <int, String>{};
  final translationOf = <int, String>{};
  final check = <int>[];

  // Runs of one role, as indexes into [lines].
  final runs = <(LineRole, List<int>)>[];
  for (var i = 0; i < lines.length; i++) {
    final role = roles[i];
    if (role == LineRole.skip) continue;
    if (runs.isNotEmpty && runs.last.$1 == role) {
      runs.last.$2.add(i);
    } else {
      runs.add((role, [i]));
    }
  }

  var owner = <int>[];
  for (final (role, run) in runs) {
    if (role == LineRole.lyrics) {
      owner = run;
      continue;
    }
    final target = role == LineRole.romaji ? romajiOf : translationOf;
    if (owner.isEmpty) {
      check.add(run.first + 1);
      continue;
    }
    if (run.length != owner.length) check.add(run.first + 1);
    // Line by line, or the lyric lines just above a shorter run.
    final take = run.length < owner.length ? run.length : owner.length;
    final from = owner.length - take;
    for (var k = 0; k < take; k++) {
      // A second run of the same role for these lines: the first stays.
      target.putIfAbsent(owner[from + k], () => lines[run[k]].text);
    }
  }

  final lyricIndexes = [
    for (var i = 0; i < lines.length; i++)
      if (roles[i] == LineRole.lyrics) i,
  ];
  final translated = translationOf.isNotEmpty;
  final verses = <List<String>>[];
  int? verse;
  for (final i in lyricIndexes) {
    if (lines[i].verse != verse) {
      verse = lines[i].verse;
      verses.add([]);
    }
    verses.last.add(lines[i].text);
    // Every line gets one, so lines and translations keep alternating; a
    // line without one (often a line already in English) keeps its words.
    if (translated) verses.last.add(translationOf[i] ?? lines[i].text);
  }

  return (
    lyrics: [for (final v in verses) v.join('\n')].join('\n\n'),
    romaji: {
      for (final MapEntry(:key, :value) in romajiOf.entries)
        lines[key].text.trim(): value,
    },
    translated: translated,
    check: check,
    preview: [
      for (final i in lyricIndexes)
        (
          line: lines[i].text,
          romaji: romajiOf[i],
          translation: translationOf[i],
        ),
    ],
  );
}
