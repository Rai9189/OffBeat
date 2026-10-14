import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/playlist.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/playlist_provider.dart';
import '../screens/playlists_screen.dart';
import 'cover_art.dart';

/// Bottom sheet with actions for one song (opened with a long-press).
Future<void> showSongActions(BuildContext context, WidgetRef ref, Song song) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: CoverArt(coverPath: song.coverPath, size: 48),
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(song.artist, maxLines: 1),
          ),
          const Divider(),
          ListTile(
            leading: Icon(
              song.isFavorite ? Icons.favorite : Icons.favorite_border,
            ),
            title: Text(
              song.isFavorite ? 'Remove from favorites' : 'Add to favorites',
            ),
            onTap: () {
              Navigator.of(sheetContext).pop();
              ref
                  .read(songRepositoryProvider)
                  .setFavorite(song.path, !song.isFavorite);
            },
          ),
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text('Add to playlist'),
            onTap: () {
              Navigator.of(sheetContext).pop();
              showAddToPlaylist(context, ref, song);
            },
          ),
        ],
      ),
    ),
  );
}

/// Lets the user pick a playlist (or create one) and adds [song] to it.
Future<void> showAddToPlaylist(
  BuildContext context,
  WidgetRef ref,
  Song song,
) async {
  final messenger = ScaffoldMessenger.of(context);
  const newPlaylist = -1;

  final chosenId = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        final playlists =
            ref.watch(playlistsProvider).value ?? const <Playlist>[];
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.6,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                const ListTile(title: Text('Add to playlist')),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('New playlist'),
                  onTap: () => Navigator.of(sheetContext).pop(newPlaylist),
                ),
                for (final playlist in playlists)
                  ListTile(
                    leading: const Icon(Icons.queue_music),
                    title: Text(playlist.name),
                    onTap: () => Navigator.of(sheetContext).pop(playlist.id),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (chosenId == null || !context.mounted) return;

  final playlistId = chosenId == newPlaylist
      ? await createPlaylist(context, ref)
      : chosenId;
  if (playlistId == null) return;

  final added = await ref
      .read(playlistRepositoryProvider)
      .addSong(playlistId, song.path);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(added ? 'Added to playlist' : 'Already in this playlist'),
      ),
    );
}
