import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/playlist_transfer.dart';
import 'database_provider.dart';
import 'library_provider.dart';
import 'lyrics_script_provider.dart';
import 'theme_provider.dart';

/// Merges a backup, playlist file or synced data into this device, and
/// brings the app up to date with it. A provider, so a sync running in the
/// background can restore after its page has closed.
/// [synced] true for data from the other device in a sync: its settings,
/// if any, are ignored, since each device keeps its own.
final restorerProvider =
    Provider<Future<ImportResult> Function(String json, {bool synced})>(
      (ref) =>
          (json, {synced = false}) => _restore(ref, json, synced: synced),
    );

Future<ImportResult> _restore(
  Ref ref,
  String json, {
  required bool synced,
}) async {
  final library = await ref.read(songRepositoryProvider).getAll();
  final result = await PlaylistTransfer(ref.read(databaseProvider))
      .importJson(json, library, settings: !synced);
  // Only songs not hidden yet count as restored.
  final hiddenHere = ref.read(hiddenSongsProvider);
  final newlyHidden = [
    for (final path in result.hidden)
      if (!hiddenHere.contains(path)) path,
  ];
  if (newlyHidden.isNotEmpty) {
    await ref.read(hiddenSongsProvider.notifier).hide(newlyHidden);
  }
  ref.invalidate(romajiFixesProvider);
  if (result.settings) {
    // Reloaded from the restored values. Speed, pitch, crossfade and EQ
    // are set on the player at start, so those wait for the next start.
    ref
      ..invalidate(appearanceProvider)
      ..invalidate(reduceBlurProvider)
      ..invalidate(lyricsScriptProvider)
      ..invalidate(librarySortProvider);
  }
  return (
    playlists: result.playlists,
    songs: result.songs,
    missing: result.missing,
    favorites: result.favorites,
    plays: result.plays,
    hidden: newlyHidden,
    settings: result.settings,
  );
}

/// "Restored 3 playlists, 41 favorites, 1204 plays · 2 songs not found".
/// [done] and [nothing] word it for a sync instead.
String restoreMessage(
  ImportResult result, {
  String done = 'Restored',
  String nothing = 'Nothing new to restore',
}) {
  String count(int n, String one) => '$n ${n == 1 ? one : '${one}s'}';
  final restored = [
    if (result.playlists > 0) count(result.playlists, 'playlist'),
    // Songs added to playlists that were already here.
    if (result.playlists == 0 && result.songs > 0)
      '${count(result.songs, 'song')} in playlists',
    if (result.favorites > 0) count(result.favorites, 'favorite'),
    if (result.plays > 0) count(result.plays, 'play'),
    if (result.hidden.isNotEmpty) '${result.hidden.length} hidden',
  ];
  return [
    restored.isEmpty ? nothing : '$done ${restored.join(', ')}',
    if (result.missing > 0) '${count(result.missing, 'song')} not found',
    if (result.settings) 'sound settings apply next time OffBeat opens',
  ].join(' · ');
}
