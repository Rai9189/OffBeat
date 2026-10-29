import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/song_editor_provider.dart';
import '../screens/edit_song_screen.dart';
import '../screens/ringtone_screen.dart';
import '../providers/playlist_provider.dart';
import '../screens/playlists_screen.dart';
import 'cover_art.dart';
import 'song_tile.dart';
import 'dialogs.dart';

/// Bottom sheet with actions for one song (opened with its ⋮ button).
Future<void> showSongActions(BuildContext context, WidgetRef ref, Song song) {
  final isFavorite = ref.read(isFavoriteProvider(song.path));
  final isHidden = ref.read(hiddenSongsProvider).contains(song.path);

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      // Closes the sheet, then runs the action.
      VoidCallback close(void Function() action) => () {
        Navigator.of(sheetContext).pop();
        action();
      };

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                // Same look as the song's row in the list.
                leading: CoverArt(coverPath: song.coverPath, size: 52),
                title: SongTitle(song: song),
                subtitle: Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.queue_play_next_rounded),
                title: const Text('Play next'),
                onTap: close(() => playNext(context, ref, [song])),
              ),
              ListTile(
                leading: const Icon(Icons.add_to_queue_rounded),
                title: const Text('Add to queue'),
                onTap: close(() => addToQueue(context, ref, [song])),
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded),
                title: const Text('Add to playlist'),
                onTap: close(() => showAddToPlaylist(context, ref, [song])),
              ),
              ListTile(
                leading: Icon(
                  isFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                ),
                title: Text(
                  isFavorite ? 'Remove from favorites' : 'Add to favorites',
                ),
                onTap: close(
                  () => ref
                      .read(songRepositoryProvider)
                      .setFavorite(song.path, !isFavorite),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.edit_rounded),
                title: const Text('Edit tags & details'),
                onTap: close(
                  () => Navigator.of(context).push(EditSongScreen.route(song)),
                ),
              ),
              if (Platform.isAndroid)
                ListTile(
                  leading: const Icon(Icons.notifications_active_rounded),
                  title: const Text('Set as ringtone'),
                  onTap: close(
                    () =>
                        Navigator.of(context).push(RingtoneScreen.route(song)),
                  ),
                ),
              ListTile(
                leading: Icon(
                  isHidden
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                ),
                title: Text(isHidden ? 'Show in library' : 'Hide song'),
                onTap: close(
                  () => isHidden
                      ? ref.read(hiddenSongsProvider.notifier).show([song.path])
                      : hideSongs(context, ref, [song]),
                ),
              ),
              // Last, apart and in red, so it isn't tapped by mistake.
              const Divider(),
              ListTile(
                iconColor: context.colors.error,
                textColor: context.colors.error,
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Delete from device'),
                onTap: close(() => deleteSongs(context, ref, [song])),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Puts [songs] right after the current song.
Future<void> playNext(BuildContext context, WidgetRef ref, List<Song> songs) {
  _showMessage(context, '${_songCount(songs.length)} will play next');
  return ref.read(audioHandlerProvider).playNext(songs);
}

/// Puts [songs] at the end of the queue.
Future<void> addToQueue(BuildContext context, WidgetRef ref, List<Song> songs) {
  _showMessage(context, 'Added ${_songCount(songs.length)} to the queue');
  return ref.read(audioHandlerProvider).addToQueue(songs);
}

/// Hides [songs] from the library, with an Undo button.
Future<void> hideSongs(BuildContext context, WidgetRef ref, List<Song> songs) {
  final paths = [for (final song in songs) song.path];
  final hidden = ref.read(hiddenSongsProvider.notifier);
  _showMessage(
    context,
    'Hid ${_songCount(songs.length)}. Show again in Settings.',
    undo: () => hidden.show(paths),
  );
  return hidden.hide(paths);
}

/// Asks, then deletes the files of [songs] from the device.
Future<void> deleteSongs(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs,
) async {
  final one = songs.length == 1;
  final confirmed = await showConfirmDialog(
    context,
    title: one ? 'Delete song?' : 'Delete ${songs.length} songs?',
    message: one
        ? '"${songs.single.title}" will be deleted from your device. '
              "This can't be undone."
        : "The files will be deleted from your device. This can't be undone.",
  );
  if (!confirmed || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  String message;
  try {
    final failed = await ref.read(songEditorProvider).delete(songs);
    message = failed == 0
        ? 'Deleted ${_songCount(songs.length)}'
        : "Couldn't delete ${_songCount(failed)}";
  } on WriteAccessDenied catch (error) {
    message = error.toString();
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String _songCount(int count) => '$count ${count == 1 ? 'song' : 'songs'}';

void _showMessage(BuildContext context, String text, {VoidCallback? undo}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        action: undo == null
            ? null
            : SnackBarAction(label: 'Undo', onPressed: undo),
      ),
    );
}

/// Lets the user pick a playlist (or create one) and adds [songs] to it.
Future<void> showAddToPlaylist(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs,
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
                const SheetTitle('Add to playlist'),
                ListTile(
                  leading: SizedBox.square(
                    dimension: 52,
                    child: Icon(
                      Icons.add_rounded,
                      color: context.colors.primary,
                    ),
                  ),
                  title: const Text('New playlist'),
                  onTap: () => Navigator.of(sheetContext).pop(newPlaylist),
                ),
                for (final playlist in playlists)
                  ListTile(
                    // Same as on the Playlists page.
                    leading: CoverArt(coverPath: playlist.coverPath, size: 52),
                    title: Text(playlist.name),
                    subtitle: Text(
                      '${playlist.songCount} '
                      '${playlist.songCount == 1 ? 'song' : 'songs'}',
                      style: TextStyle(color: context.colors.onSurfaceVariant),
                    ),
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

  final repo = ref.read(playlistRepositoryProvider);
  var added = 0;
  for (final song in songs) {
    if (await repo.addSong(playlistId, song.path)) added++;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(switch (added) {
          0 => 'Already in this playlist',
          _ when songs.length == 1 => 'Added to playlist',
          _ => 'Added ${_songCount(added)} to playlist',
        }),
      ),
    );
}
