import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kana_kit/kana_kit.dart';
import 'package:pinyin/pinyin.dart';

final _kana = RegExp(r'[぀-ヿ]');
final _han = RegExp(r'[㐀-䶿一-鿿]');
final _hangul = RegExp(r'[가-힣]');
final _cyrillic = RegExp(r'[Ѐ-ӿ]');
final _greek = RegExp(r'[Ͱ-Ͽἀ-῿]');

/// Whether enough of [lines] are written in a script [romanize] can turn
/// into Latin letters for romanized lyrics to make sense: at least a fifth
/// of the lines with words, so a Japanese word or two in an English song
/// doesn't count.
bool hasForeignScript(Iterable<String> lines) {
  final worded = [
    for (final l in lines)
      if (l.trim().isNotEmpty) l,
  ];
  final foreign = worded.where(
    (line) =>
        _kana.hasMatch(line) ||
        _han.hasMatch(line) ||
        _hangul.hasMatch(line) ||
        _cyrillic.hasMatch(line) ||
        _greek.hasMatch(line),
  );
  return worded.isNotEmpty && foreign.length * 5 >= worded.length;
}

/// One word of Hepburn romaji: syllables like ka, shi, tsu, kyo, a lone n,
/// and a doubled consonant before its syllable (kitto, issho, matcha).
final _romajiWord = RegExp(
  r'^(?:(?:[kgsztdnhbpmyrwfjc]?y|sh|ch|ts|[kgsztdnhbpmyrwfj])?'
  r"[aiueoāīūēō]+|n'?|([kgsztdbpmcf])(?=\1|ch))+$",
);

/// Whether one [line] reads as romaji: at least two words, nearly all of
/// them romaji syllables ("kimi no koe", not "I heard your voice").
bool looksLikeRomajiLine(String line) {
  if (hasForeignScript([line])) return false;
  final words = [
    for (final word in line.toLowerCase().split(RegExp(r"[^a-zāīūēō']+")))
      if (word.replaceAll("'", '').isNotEmpty) word.replaceAll("'", ''),
  ];
  if (words.length < 2) return false;
  return words.where(_romajiWord.hasMatch).length >= words.length * 0.8;
}

/// Whether [lines] look like Japanese written in Latin letters (romaji)
/// rather than English: nearly every word is made of romaji syllables.
/// English has too many words like "the", "and" or "love" that aren't.
bool looksLikeRomaji(Iterable<String> lines) {
  final words = [
    for (final line in lines)
      for (final word in line.toLowerCase().split(RegExp(r"[^a-zāīūēō']+")))
        if (word.replaceAll("'", '').isNotEmpty) word.replaceAll("'", ''),
  ];
  if (words.length < 20 || hasForeignScript(lines)) return false;
  final romaji = words.where(_romajiWord.hasMatch).length;
  return romaji >= words.length * 0.9;
}

/// Lyrics in Latin letters: Japanese as romaji, Chinese as pinyin, Korean
/// in the Revised Romanization, Russian and Greek letter by letter. Lines
/// already in Latin letters come back as they were.
///
/// Kanji need a dictionary to be read: Kuromoji on Android
/// (android/.../Japanese.kt), MeCab with the same dictionary on Windows
/// (windows/runner/japanese.cpp). Elsewhere kanji stay as written and only
/// the kana around them are romanized.
///
/// [fixes] (word as written → romaji) override the dictionary: on Android
/// for whole words as the dictionary splits them; elsewhere the word is
/// swapped for its reading before the line is read. A fix for a whole line
/// (Add romaji, or a line typed by hand) is that line's romaji as written.
Future<List<String>> romanize(
  List<String> lines, {
  Map<String, String> fixes = const {},
  ReadingStore? store,
}) async {
  // Kanji are Japanese when kana appear anywhere in the song, else Chinese.
  final japanese = lines.any(_kana.hasMatch);
  final words = japanese ? await _japaneseWords(lines, store) : null;
  return [
    for (final (i, line) in lines.indexed)
      if (fixes[line.trim()] case final own?)
        own
      else
        switch (words?[i]) {
          // No reading for this line: kanji stay, the kana around them read.
          null => romanizeLine(
            applyFixes(line, fixes, japanese),
            japanese: japanese,
          ),
          final lineWords => romanizeLine(
            line,
            japanese: true,
            reading: [
              for (final word in _joinRepeats(lineWords, line))
                switch (fixes[word.word]) {
                  final romaji? => _kanaKit.toKatakana(romaji),
                  null => word.reading,
                },
            ].join(' '),
          ),
        },
  ];
}

/// Where dictionary readings are kept by line (SettingsRepository), so a
/// device without the dictionary reads lines the phone already read.
typedef ReadingStore = ({
  Future<Map<String, List<String>>> Function(Iterable<String> lines) get,
  Future<void> Function(Map<String, List<String>> readings) put,
});

/// The words of [line] with the romaji the dictionary gives each, for
/// picking the one the song sings differently. Null without the dictionary
/// (Android and Windows have one).
Future<List<({String word, String romaji})>?> romajiWords(
  String line, {
  ReadingStore? store,
}) async {
  final words = (await _japaneseWords([line], store))?.single;
  if (words == null) return null;
  return [
    for (final word in _joinRepeats(words, line))
      if (word.word.trim().isNotEmpty &&
          !RegExp(r'^[\p{P}\p{S}]+$', unicode: true).hasMatch(word.word))
        (word: word.word, romaji: _romaji(word.reading).trim()),
  ];
}

/// Each line split into words, each with its reading in kana: Kuromoji on
/// Android (android/.../Japanese.kt), MeCab with the same dictionary on
/// Windows (windows/runner/japanese.cpp). Null where neither is there.
Future<List<List<({String word, String reading})>?>?> _japaneseWords(
  List<String> lines,
  ReadingStore? store,
) async {
  // Both Android (Kuromoji) and Windows (MeCab) carry the dictionary locally:
  // read directly from it first and keep the result for devices without one,
  // so updated dictionary rules take effect right away instead of being
  // shadowed by older synced readings.
  final read = await _dictionaryWords(lines);
  if (read != null) {
    await store?.put({
      for (final (i, line) in lines.indexed)
        if (read[i].isNotEmpty)
          line: [
            for (final w in read[i]) ...[w.word, w.reading],
          ],
    });
    return read;
  }
  return _savedWords(lines, store);
}

/// 々 repeats the kanji before it. The dictionaries leave it as a word of
/// its own with no reading, so it joins the word before, read twice: the
/// second time voiced, as in most such words (星々 hoshiboshi, 人々 hitobito,
/// 木々 kigi). One that isn't (散々 is sanzan, but 山々 yamayama has nothing
/// to voice) can be fixed as a whole word. Also joins rendaku compounds that
/// IPADIC splits (千本 + 桜 → 千本桜 senbonzakura).
List<({String word, String reading})> _joinRepeats(
  List<({String word, String reading})> words, [
  String? line,
]) {
  final joined = <({String word, String reading})>[];
  var cursor = 0;
  for (final word in words) {
    var adjacent = true;
    if (line != null && word.word.isNotEmpty) {
      final at = line.indexOf(word.word, cursor);
      if (at >= 0) {
        adjacent = at == cursor;
        cursor = at + word.word.length;
      }
    }
    if (word.word == '々' && joined.isNotEmpty) {
      final before = joined.removeLast();
      joined.add((
        word: '${before.word}々',
        reading: before.reading + _voiced(before.reading),
      ));
    } else if (adjacent &&
        word.word == '桜' &&
        joined.isNotEmpty &&
        joined.last.word == '千本') {
      final before = joined.removeLast();
      joined.add((
        word: '${before.word}桜',
        reading: before.reading + _voiced(word.reading),
      ));
    } else {
      joined.add(word);
    }
  }
  return joined;
}

const _unvoiced =
    'かきくけこさしすせそたちつてとはひふへほ'
    'カキクケコサシスセソタチツテトハヒフヘホ';
const _voicedKana =
    'がぎぐげござじずぜぞだぢづでどばびぶべぼ'
    'ガギグゲゴザジズゼゾダヂヅデドバビブベボ';

/// [reading] with its first kana voiced: ホシ → ボシ, キ → ギ.
String _voiced(String reading) {
  final i = reading.isEmpty ? -1 : _unvoiced.indexOf(reading[0]);
  return i < 0 ? reading : _voicedKana[i] + reading.substring(1);
}

/// The readings kept in [store] for [lines] (null for a line without
/// one), or null when none of them has one.
Future<List<List<({String word, String reading})>?>?> _savedWords(
  List<String> lines,
  ReadingStore? store,
) async {
  if (store == null) return null;
  final saved = await store.get(lines);
  if (saved.isEmpty) return null;
  return [
    for (final line in lines)
      switch (saved[line]) {
        null => null,
        final flat => [
          for (var i = 0; i + 1 < flat.length; i += 2)
            (word: flat[i], reading: flat[i + 1]),
        ],
      },
  ];
}

/// The dictionary's words and readings for [lines], or null without one.
Future<List<List<({String word, String reading})>>?> _dictionaryWords(
  List<String> lines,
) async {
  if (!Platform.isAndroid && !Platform.isWindows) return null;
  try {
    final flat = await const MethodChannel('offbeat/japanese')
        .invokeListMethod<List<Object?>>('words', {'lines': lines});
    // Windows reads Japanese only with its Japanese language installed;
    // without it every line comes back empty: no dictionary, then.
    if (flat == null || flat.every((line) => line.isEmpty)) return null;
    return [
      for (final line in flat)
        [
          for (var i = 0; i + 1 < line.length; i += 2)
            (word: line[i]! as String, reading: line[i + 1]! as String),
        ],
    ];
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

/// [line] with each word in [fixes] swapped for its reading: in hiragana
/// for Japanese, so it reads on with the words around it; else as written.
/// Longer words go first, so 未来 wins over 来.
String applyFixes(String line, Map<String, String> fixes, bool japanese) {
  final words = fixes.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final word in words) {
    final romaji = fixes[word]!;
    line = line.replaceAll(
      word,
      japanese ? _kanaKit.toHiragana(romaji) : ' $romaji ',
    );
  }
  return line;
}

/// Whether [char] is a kanji (or Chinese character).
bool isKanji(String char) => _han.hasMatch(char);

/// One line; [reading] is its katakana reading when there is one.
String romanizeLine(String line, {required bool japanese, String? reading}) {
  if (!hasForeignScript([line])) return line;
  var out = line;
  if (japanese) {
    out = _romaji(reading ?? line);
  } else if (_han.hasMatch(out)) {
    try {
      out = PinyinHelper.getPinyin(
        out,
        separator: ' ',
        format: PinyinFormat.WITH_TONE_MARK,
      );
    } on PinyinException {
      // A character with no reading: leave the line as written.
    }
  }
  if (_hangul.hasMatch(out)) out = _korean(out);
  if (_cyrillic.hasMatch(out)) out = _letters(out, _cyrillicLatin);
  if (_greek.hasMatch(out)) out = _letters(out, _greekLatin);
  return out.replaceAll(RegExp(r' {2,}'), ' ').trim();
}

const _kanaKit = KanaKit();

/// Kana to romaji. A long vowel mark doubles its vowel (コーヒー → koohii)
/// and Japanese punctuation becomes ours.
String _romaji(String text) => _kanaKit
    .toRomaji(text)
    .replaceAllMapped(RegExp('([aeiou])[-ー]'), (m) => '${m[1]}${m[1]}')
    .replaceAll('、', ', ')
    .replaceAll('。', '. ')
    .replaceAll('「', '"')
    .replaceAll('」', '"')
    .replaceAll('！', '!')
    .replaceAll('？', '?')
    .replaceAll('　', ' ');

// Revised Romanization of Korean, syllable by syllable.
const _initials = [
  'g', 'kk', 'n', 'd', 'tt', 'r', 'm', 'b', 'pp', 's', 'ss', '', 'j', //
  'jj', 'ch', 'k', 't', 'p', 'h',
];
const _medials = [
  'a', 'ae', 'ya', 'yae', 'eo', 'e', 'yeo', 'ye', 'o', 'wa', 'wae', 'oe', //
  'yo', 'u', 'wo', 'we', 'wi', 'yu', 'eu', 'ui', 'i',
];
const _finals = [
  '', 'k', 'k', 'k', 'n', 'n', 'n', 't', 'l', 'k', 'm', 'l', 'l', 'l', //
  'p', 'l', 'm', 'p', 'p', 't', 't', 'ng', 't', 't', 'k', 't', 'p', 't',
];

String _korean(String text) {
  final out = StringBuffer();
  for (final rune in text.runes) {
    if (rune < 0xAC00 || rune > 0xD7A3) {
      out.writeCharCode(rune);
      continue;
    }
    final code = rune - 0xAC00;
    out
      ..write(_initials[code ~/ 588])
      ..write(_medials[(code % 588) ~/ 28])
      ..write(_finals[code % 28]);
  }
  return out.toString();
}

const _cyrillicLatin = {
  'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'yo', //
  'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm',
  'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
  'ф': 'f', 'х': 'kh', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'shch',
  'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya', 'і': 'i',
  'ї': 'yi', 'є': 'ye', 'ґ': 'g',
};

const _greekLatin = {
  'α': 'a', 'ά': 'a', 'β': 'v', 'γ': 'g', 'δ': 'd', 'ε': 'e', 'έ': 'e', //
  'ζ': 'z', 'η': 'i', 'ή': 'i', 'θ': 'th', 'ι': 'i', 'ί': 'i', 'ϊ': 'i',
  'ΐ': 'i', 'κ': 'k', 'λ': 'l', 'μ': 'm', 'ν': 'n', 'ξ': 'x', 'ο': 'o',
  'ό': 'o', 'π': 'p', 'ρ': 'r', 'σ': 's', 'ς': 's', 'τ': 't', 'υ': 'y',
  'ύ': 'y', 'ϋ': 'y', 'ΰ': 'y', 'φ': 'f', 'χ': 'ch', 'ψ': 'ps', 'ω': 'o',
  'ώ': 'o',
};

/// Letter by letter through [table], keeping capitals capital.
String _letters(String text, Map<String, String> table) {
  final out = StringBuffer();
  for (final char in text.split('')) {
    final lower = char.toLowerCase();
    final latin = table[lower];
    if (latin == null) {
      out.write(char);
    } else if (char != lower && latin.isNotEmpty) {
      out.write(latin[0].toUpperCase() + latin.substring(1));
    } else {
      out.write(latin);
    }
  }
  return out.toString();
}
