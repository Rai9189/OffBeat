import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/playlist.dart';
import '../models/song.dart';
import 'database_provider.dart';
import 'online_provider.dart';

final playlistsProvider = StreamProvider<List<Playlist>>(
  (ref) => ref.watch(playlistRepositoryProvider).watchAll(),
);

/// One playlist by id; null after it was deleted.
final playlistProvider = StreamProvider.family<Playlist?, int>(
  (ref, id) => ref.watch(playlistRepositoryProvider).watch(id),
);

/// Songs of one playlist, in playlist order. Online songs only show while
/// online features are on.
final playlistSongsProvider = StreamProvider.family<List<Song>, int>((ref, id) {
  final online = ref.watch(onlineProvider);
  return ref
      .watch(playlistRepositoryProvider)
      .watchSongs(id)
      .map(
        (songs) => online
            ? songs
            : [
                for (final song in songs)
                  if (!song.isOnline) song,
              ],
      );
});
