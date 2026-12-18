import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/romanizer.dart';
import 'database_provider.dart';

/// How lyrics written in other scripts (Japanese, Korean, Chinese, ...)
/// are shown.
enum LyricsScript {
  original('Original'),
  romanized('Romanized'),
  both('Original and romanized');

  const LyricsScript(this.label);

  final String label;

  /// The next one, for the button that cycles through them.
  LyricsScript get next => values[(index + 1) % values.length];
}

/// The chosen [LyricsScript], remembered.
final lyricsScriptProvider =
    NotifierProvider<LyricsScriptNotifier, LyricsScript>(
      LyricsScriptNotifier.new,
    );

class LyricsScriptNotifier extends Notifier<LyricsScript> {
  @override
  LyricsScript build() {
    ref.read(settingsRepositoryProvider).getLyricsScript().then((saved) {
      final script = LyricsScript.values.asNameMap()[saved];
      if (ref.mounted && script != null) state = script;
    });
    return LyricsScript.original;
  }

  Future<void> set(LyricsScript script) async {
    state = script;
    await ref.read(settingsRepositoryProvider).setLyricsScript(script.name);
  }
}

/// Readings fixed by hand in one song's romaji (word as written → romaji),
/// for kanji the dictionary reads one way and the song sings another.
// Kept by file path; moveSongSettings hands them over on a rename or move.
final romajiFixesProvider =
    NotifierProvider.family<RomajiFixes, Map<String, String>, String>(
      RomajiFixes.new,
    );

class RomajiFixes extends Notifier<Map<String, String>> {
  RomajiFixes(this.songPath);

  final String songPath;

  @override
  Map<String, String> build() {
    ref.read(settingsRepositoryProvider).getRomajiFixes(songPath).then((saved) {
      if (ref.mounted && saved.isNotEmpty) state = {...saved, ...state};
    });
    return const {};
  }

  /// Reads [word] as [romaji] in this song; null takes the fix away.
  Future<void> set(String word, String? romaji) async {
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (key != word) key: value,
      word: ?romaji,
    };
    await ref.read(settingsRepositoryProvider).setRomajiFixes(songPath, state);
  }

  /// Takes the fixes for [keys] (words, or whole lines) away, in one save.
  Future<void> removeAll(Iterable<String> keys) async {
    final gone = keys.toSet();
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (!gone.contains(key)) key: value,
    };
    await ref.read(settingsRepositoryProvider).setRomajiFixes(songPath, state);
  }

  /// Adds [fixes] (words, or whole lines with their own romaji), replacing
  /// those already there, in one save.
  Future<void> setAll(Map<String, String> fixes) async {
    state = {...state, ...fixes};
    await ref.read(settingsRepositoryProvider).setRomajiFixes(songPath, state);
  }
}

/// Japanese readings kept by lyric line in settings, so lines read on the
/// phone read the same on a computer without a dictionary (they sync).
final readingStoreProvider = Provider<ReadingStore>((ref) {
  final settings = ref.watch(settingsRepositoryProvider);
  return (get: settings.getReadings, put: settings.putReadings);
});
