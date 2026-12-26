import 'dart:convert';
import 'dart:math';

/// One line of synced lyrics.
class LyricLine {
  const LyricLine(this.time, this.text, {this.translation});

  /// When the line starts.
  final Duration time;
  final String text;

  /// The line in another language, shown smaller under it.
  final String? translation;

  @override
  bool operator ==(Object other) =>
      other is LyricLine &&
      other.time == time &&
      other.text == text &&
      other.translation == translation;

  @override
  int get hashCode => Object.hash(time, text, translation);

  @override
  String toString() => 'LyricLine($time, $text, $translation)';
}

final _timeTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final _offsetTag = RegExp(
  r'^\[offset:\s*([+-]?\d+)\s*\]',
  caseSensitive: false,
);

/// Parses an `.lrc` file: lines like `[01:23.45]Some words`.
///
/// - A line may have several time tags (`[00:10.00][01:10.00]Chorus`).
/// - Info tags such as `[ar:Artist]` are ignored.
/// - `[offset:+500]` shifts every line (milliseconds; positive = earlier).
/// - A second line with the same time as an earlier one is that line's
///   translation, as many lyric sites write them.
///
/// Returns the lines sorted by time; empty when the file has no time tags.
List<LyricLine> parseLrc(String content) {
  final lines = <LyricLine>[];
  // Where each time's line is, to attach a translation to it.
  final at = <Duration, int>{};
  var offset = Duration.zero;

  for (final raw in content.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    final offsetMatch = _offsetTag.firstMatch(line);
    if (offsetMatch != null) {
      offset = Duration(milliseconds: int.tryParse(offsetMatch.group(1)!) ?? 0);
      continue;
    }

    final tags = <Duration>[];
    var rest = line;
    while (true) {
      final match = _timeTag.matchAsPrefix(rest);
      if (match == null) break;
      tags.add(_toDuration(match));
      rest = rest.substring(match.end);
    }
    if (tags.isEmpty) continue;

    final text = rest.trim();
    for (final time in tags) {
      final first = at[time];
      if (first != null &&
          lines[first].translation == null &&
          lines[first].text.isNotEmpty &&
          text.isNotEmpty) {
        lines[first] = LyricLine(time, lines[first].text, translation: text);
      } else {
        at.putIfAbsent(time, () => lines.length);
        lines.add(LyricLine(time, text));
      }
    }
  }

  lines.sort((a, b) => a.time.compareTo(b.time));
  if (offset == Duration.zero) return lines;
  return [
    for (final line in lines)
      LyricLine(
        line.time - offset < Duration.zero ? Duration.zero : line.time - offset,
        line.text,
        translation: line.translation,
      ),
  ];
}

Duration _toDuration(Match match) {
  final minutes = int.parse(match.group(1)!);
  final seconds = int.parse(match.group(2)!);
  final fraction = match.group(3);
  // ".5" = 500 ms, ".45" = 450 ms, ".456" = 456 ms.
  final millis = fraction == null
      ? 0
      : int.parse(fraction.padRight(3, '0').substring(0, 3));
  return Duration(minutes: minutes, seconds: seconds, milliseconds: millis);
}

/// Index of the line being sung at [position], or -1 before the first line.
int currentLyricIndex(List<LyricLine> lines, Duration position) {
  var index = -1;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].time > position) break;
    index = i;
  }
  return index;
}

/// `[01:23.45]` for [time], as LRC files write it.
String lrcTime(Duration time) {
  String two(int n) => n.toString().padLeft(2, '0');
  final hundredths = time.inMilliseconds % 1000 ~/ 10;
  return '[${two(time.inMinutes)}:${two(time.inSeconds % 60)}.${two(hundredths)}]';
}

/// [content] with every time tag moved by [by] (negative = earlier, never
/// before zero). Lines without a time tag stay as they are.
String shiftLrc(String content, Duration by) =>
    content.replaceAllMapped(_timeTag, (match) {
      final time = _toDuration(match) + by;
      return lrcTime(time < Duration.zero ? Duration.zero : time);
    });

/// The `[offset:]` of [content]: how much earlier than their tags its
/// lines show.
Duration _offsetOf(String content) {
  for (final raw in content.split(RegExp(r'\r?\n'))) {
    final match = _offsetTag.firstMatch(raw.trim());
    if (match != null) {
      return Duration(milliseconds: int.tryParse(match[1]!) ?? 0);
    }
  }
  return Duration.zero;
}

/// [content] with the line shown at [from] (and its translation) moved to
/// [to]; with [after], every later line moves by as much. Times are as
/// [parseLrc] shows them, after any `[offset:]`.
String retimeLrc(
  String content,
  Duration from,
  Duration to, {
  bool after = false,
}) {
  final at = from + _offsetOf(content);
  final by = to - from;
  return content.replaceAllMapped(_timeTag, (match) {
    final time = _toDuration(match);
    if (time != at && !(after && time > at)) return match[0]!;
    final moved = time + by;
    return lrcTime(moved < Duration.zero ? Duration.zero : moved);
  });
}

/// [content] with an instrumental break (a timed row without words) at
/// [at], placed before the first row that comes later. [at] as
/// [parseLrc] shows it.
String addLrcBreak(String content, Duration at) {
  final tag = at + _offsetOf(content);
  final rows = const LineSplitter().convert(content);
  final before = rows.indexWhere((raw) {
    final match = _timeTag.matchAsPrefix(raw.trim());
    return match != null && _toDuration(match) > tag;
  });
  rows.insert(before < 0 ? rows.length : before, lrcTime(tag));
  return rows.join('\n');
}

/// [content] without the instrumental break (a timed row without words)
/// shown at [at].
String removeLrcBreak(String content, Duration at) {
  final tag = at + _offsetOf(content);
  final out = <String>[];
  for (final raw in const LineSplitter().convert(content)) {
    final match = _timedRow.firstMatch(raw.trim());
    if (match == null || match[2]!.trim().isNotEmpty) {
      out.add(raw);
      continue;
    }
    // A row may carry several times; only this one goes.
    final kept = [
      for (final t in _timeTag.allMatches(match[1]!))
        if (_toDuration(t) != tag) t[0]!,
    ];
    if (kept.isNotEmpty) out.add(kept.join());
  }
  return out.join('\n');
}

/// Lyrics without their time tags, one line per row; info tags dropped.
List<String> stripLrc(String content) => [
  for (final raw in const LineSplitter().convert(content))
    if (!_infoTag.hasMatch(raw.trim())) raw.replaceAll(_timeTag, '').trim(),
];

final _infoTag = RegExp(r'^\[[a-zA-Z#]+:.*\]$');

/// The non-empty lines of [text], in verses split by blank lines.
List<List<String>> lyricVerses(String text) {
  final verses = <List<String>>[[]];
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isNotEmpty) {
      verses.last.add(line);
    } else if (verses.last.isNotEmpty) {
      verses.add([]);
    }
  }
  if (verses.last.isEmpty) verses.removeLast();
  return verses;
}

/// A timed LRC row: its time tags and its words.
final _timedRow = RegExp(r'^((?:\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\])+)(.*)$');

/// Calls [line] for each synced row a translation goes with (time tags,
/// words) and [other] for every other row. A row with only earlier times is
/// already a translation; it goes to [old]. Times are compared as times, as
/// [parseLrc] does: [00:12.30] is [00:12.300], and a line with several times
/// may have a translation at each.
void _eachLrcRow(
  String lyrics, {
  required void Function(String raw, String tags, String words) line,
  void Function(String raw)? other,
  void Function(String raw)? old,
}) {
  final seen = <Duration>{};
  for (final raw in const LineSplitter().convert(lyrics)) {
    final match = _timedRow.firstMatch(raw.trim());
    final words = match?[2]!.trim() ?? '';
    if (match == null || words.isEmpty) {
      other?.call(raw);
      // toList: every time is noted, not only up to the first new one.
    } else if (_times(match[1]!).where(seen.add).toList().isNotEmpty) {
      line(raw, match[1]!, words);
    } else {
      old?.call(raw);
    }
  }
}

Iterable<Duration> _times(String tags) =>
    _timeTag.allMatches(tags).map(_toDuration);

/// The lyric lines a translation pairs with, verse by verse. Synced lyrics
/// are one verse: LRC doesn't mark where verses end.
List<List<String>> versesToTranslate(String lyrics) {
  if (parseLrc(lyrics).isEmpty) return lyricVerses(lyrics);
  final lines = <String>[];
  _eachLrcRow(lyrics, line: (_, _, words) => lines.add(words));
  return [lines];
}

List<List<String>> _translationVerses(String lyrics, String translation) {
  final verses = lyricVerses(translation);
  return parseLrc(lyrics).isEmpty ? verses : [verses.expand((v) => v).toList()];
}

/// How [translation] lines up with [lyrics], verse by verse: the verse's
/// first line and how many lines each side has. Extra translation verses
/// come last, with an empty label.
List<({String label, int lines, int translated})> translationFit(
  String lyrics,
  String translation,
) {
  final ours = versesToTranslate(lyrics);
  final theirs = _translationVerses(lyrics, translation);
  return [
    for (var i = 0; i < max(ours.length, theirs.length); i++)
      (
        label: i < ours.length && ours[i].isNotEmpty ? ours[i].first : '',
        lines: i < ours.length ? ours[i].length : 0,
        translated: i < theirs.length ? theirs[i].length : 0,
      ),
  ];
}

/// Each verse of [lyrics] with the line of [pasted] (a translation or
/// romaji) that goes with each of its lines; null where the pasted verse
/// runs short.
List<List<({String line, String? paired})>> pairLines(
  String lyrics,
  String pasted,
) {
  final ours = versesToTranslate(lyrics);
  final theirs = _translationVerses(lyrics, pasted);
  return [
    for (var v = 0; v < ours.length; v++)
      [
        for (var i = 0; i < ours[v].length; i++)
          (
            line: ours[v][i],
            paired: v < theirs.length && i < theirs[v].length
                ? theirs[v][i]
                : null,
          ),
      ],
  ];
}

/// [lyrics] with each line followed by its line of [translation]. Plain
/// lyrics come out alternating, verse by verse; synced ones get each
/// translation at its line's time, replacing any translation they had.
/// Only for a [translation] whose [translationFit] matches everywhere.
String addTranslation(String lyrics, String translation) {
  final theirs = _translationVerses(lyrics, translation);
  if (parseLrc(lyrics).isEmpty) {
    final ours = lyricVerses(lyrics);
    return [
      for (var v = 0; v < ours.length; v++)
        [
          for (var i = 0; i < ours[v].length; i++) ...[
            ours[v][i],
            theirs[v][i],
          ],
        ].join('\n'),
    ].join('\n\n');
  }
  final out = <String>[];
  var next = 0;
  _eachLrcRow(
    lyrics,
    line: (raw, tags, _) => out
      ..add(raw)
      ..add('$tags${theirs.single[next++]}'),
    other: out.add,
  );
  return out.join('\n');
}

/// The translation of each line of [lyrics], in order, for moving it onto
/// other lyrics of the same song ([withTranslations]); '' for a line
/// without one. Null when nothing is translated. Synced lyrics only: plain
/// ones don't mark which lines are the translation.
List<String>? lyricTranslations(String lyrics) {
  final rows = <String?>[];
  // Which row has the line of each time.
  final at = <Duration, int>{};
  _eachLrcRow(
    lyrics,
    line: (_, tags, _) {
      for (final time in _times(tags)) {
        at.putIfAbsent(time, () => rows.length);
      }
      rows.add(null);
    },
    old: (raw) {
      final match = _timedRow.firstMatch(raw.trim())!;
      rows[at[_times(match[1]!).first]!] ??= match[2]!.trim();
    },
  );
  if (rows.every((t) => t == null)) return null;
  return [for (final t in rows) t ?? ''];
}

/// [lyrics] without the translation under their lines: synced lyrics lose
/// the rows repeating an earlier time; plain ones, laid out [alternating]
/// (line, translation, line, ...), every second line of each verse. Plain
/// lyrics not known to alternate come back as they were.
String withoutTranslations(String lyrics, {bool alternating = false}) {
  if (parseLrc(lyrics).isEmpty) {
    if (!alternating) return lyrics;
    return [
      for (final verse in lyricVerses(lyrics))
        [for (var i = 0; i < verse.length; i += 2) verse[i]].join('\n'),
    ].join('\n\n');
  }
  final out = <String>[];
  _eachLrcRow(lyrics, line: (raw, _, _) => out.add(raw), other: out.add);
  return out.join('\n');
}

/// [lyrics] with [translations] (from [lyricTranslations]) under their
/// lines, one each, in order. Null when they don't line up: a different
/// number of lines, or a line left untranslated.
String? withTranslations(String lyrics, List<String> translations) {
  if (translations.any((t) => t.isEmpty)) return null;
  final verses = versesToTranslate(lyrics);
  if (verses.fold(0, (n, v) => n + v.length) != translations.length) {
    return null;
  }
  // Grouped like the lyrics' verses, as addTranslation pairs them.
  var at = 0;
  final translation = [
    for (final verse in verses)
      translations.sublist(at, at += verse.length).join('\n'),
  ].join('\n\n');
  return addTranslation(lyrics, translation);
}
