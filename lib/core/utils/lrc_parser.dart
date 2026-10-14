/// One line of synced lyrics.
class LyricLine {
  const LyricLine(this.time, this.text);

  /// When the line starts.
  final Duration time;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is LyricLine && other.time == time && other.text == text;

  @override
  int get hashCode => Object.hash(time, text);

  @override
  String toString() => 'LyricLine($time, $text)';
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
///
/// Returns the lines sorted by time; empty when the file has no time tags.
List<LyricLine> parseLrc(String content) {
  final lines = <LyricLine>[];
  var offset = Duration.zero;

  for (final raw in content.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    final offsetMatch = _offsetTag.firstMatch(line);
    if (offsetMatch != null) {
      offset = Duration(milliseconds: int.parse(offsetMatch.group(1)!));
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
      lines.add(LyricLine(time, text));
    }
  }

  lines.sort((a, b) => a.time.compareTo(b.time));
  if (offset == Duration.zero) return lines;
  return [
    for (final line in lines)
      LyricLine(
        line.time - offset < Duration.zero ? Duration.zero : line.time - offset,
        line.text,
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
