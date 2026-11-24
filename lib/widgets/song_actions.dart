import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/song_editor_provider.dart';
import '../screens/album_screen.dart';
import '../screens/edit_song_screen.dart';
import '../screens/ringtone_screen.dart';
import '../providers/playlist_provider.dart';
import '../screens/playlists_screen.dart';
import 'cover_art.dart';
import 'glass.dart';
import 'song_tile.dart';
import 'dialogs.dart';

/// Actions for one song, opened with its ⋮ button. Phones get a glass sheet
/// from the bottom, within thumb reach; the laptop layout a glass panel
/// hung off the button, like a desktop menu.
///
/// [at] is where a right click landed, for the menu to open there.
Future<void> showSongActions(
  BuildContext context,
  WidgetRef ref,
  Song song, {
  Offset? at,
}) {
  Widget menu(BuildContext menuContext) {
    // Closes the menu, then runs the action.
    VoidCallback close(void Function() action) => () {
      Navigator.of(menuContext).pop();
      action();
    };
    // Its own Material inside the glass, so rows show their tap and hover.
    return Material(
      type: MaterialType.transparency,
      child: _SongMenu(song: song, close: close, actionsContext: context),
    );
  }

  if (!context.isWideLayout) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Glass(
        color: sheetContext.colors.glassRaised,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Radii.large),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 8),
            child: menu(sheetContext),
          ),
        ),
      ),
    );
  }

  // Below the button, or above it when the button is low on the screen.
  final box = context.findRenderObject()! as RenderBox;
  final anchor = at != null
      ? Rect.fromLTWH(at.dx, at.dy, 0, 0)
      : box.localToGlobal(Offset.zero) & box.size;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: Colors.transparent,
    transitionDuration: context.motion(const Duration(milliseconds: 150)),
    transitionBuilder: (context, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: ScaleTransition(
        scale: Tween(begin: 0.95, end: 1.0).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        alignment: Alignment.topRight,
        child: child,
      ),
    ),
    pageBuilder: (menuContext, _, _) {
      final screen = MediaQuery.sizeOf(menuContext);
      final below = anchor.center.dy < screen.height / 2;
      return Stack(
        children: [
          Positioned(
            right: screen.width - anchor.right,
            top: below ? anchor.bottom : null,
            bottom: below ? null : screen.height - anchor.top,
            width: 300,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: below
                    ? screen.height - anchor.bottom - 16
                    : anchor.top - 16,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Radii.large),
                    boxShadow: const [
                      BoxShadow(color: Color(0x40000000), blurRadius: 24),
                    ],
                  ),
                  child: Glass(
                    color: menuContext.colors.glassRaised,
                    borderRadius: BorderRadius.circular(Radii.large),
                    outlined: true,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: menu(menuContext),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The menu's rows: the song with its heart, the three actions used most as
/// tiles, then the rest, with the ones that remove things apart at the end.
class _SongMenu extends ConsumerWidget {
  const _SongMenu({
    required this.song,
    required this.close,
    required this.actionsContext,
  });

  final Song song;
  final VoidCallback Function(void Function() action) close;

  /// Where the actions run from: it stays when the menu closes.
  final BuildContext actionsContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorite = ref.watch(isFavoriteProvider(song.path));
    final isHidden = ref.watch(hiddenSongsProvider).contains(song.path);
    // Whether an online song was kept (favorite, playlist); local songs
    // always are.
    final isSaved = ref.watch(
      allSongsProvider.select(
        (songs) => songs.value?.any((s) => s.path == song.path) ?? false,
      ),
    );
    final outer = actionsContext;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.only(left: 16, right: 8),
          leading: CoverArt(
            coverPath: song.coverPath,
            title: song.title,
            artist: song.artist,
            size: 48,
          ),
          title: SongTitle(song: song),
          subtitle: Text(
            [song.artist, ?song.album].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.colors.onSurfaceVariant),
          ),
          // Stays open, so the heart filling in shows it worked.
          trailing: IconButton(
            tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
            color: isFavorite
                ? context.colors.primary
                : context.colors.onSurfaceVariant,
            icon: Icon(
              isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
            ),
            onPressed: () async {
              HapticFeedback.lightImpact();
              await keepOnlineSongs(ref, [song]);
              await ref
                  .read(songRepositoryProvider)
                  .setFavorite(song.path, !isFavorite);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(
            children: [
              _Tile(
                icon: Icons.queue_play_next_rounded,
                label: 'Play next',
                onTap: close(() => playNext(outer, ref, [song])),
              ),
              const SizedBox(width: 8),
              _Tile(
                icon: Icons.add_to_queue_rounded,
                label: 'Add to queue',
                onTap: close(() => addToQueue(outer, ref, [song])),
              ),
              const SizedBox(width: 8),
              _Tile(
                icon: Icons.playlist_add_rounded,
                label: 'Playlist',
                onTap: close(() => showAddToPlaylist(outer, ref, [song])),
              ),
            ],
          ),
        ),
        if (song.album case final album? when album.trim().isNotEmpty)
          _Row(
            icon: Icons.album_rounded,
            label: 'Go to album',
            onTap: close(
              () => Navigator.of(outer).push(AlbumScreen.route(album.trim())),
            ),
          ),
        if (song.artist != Song.unknownArtist)
          _Row(
            icon: Icons.person_rounded,
            label: 'Go to artist',
            onTap: close(
              () => Navigator.of(outer).push(ArtistScreen.route(song.artist)),
            ),
          ),
        // Online songs have no file to edit or cut.
        if (!song.isOnline)
          _Row(
            icon: Icons.edit_rounded,
            label: 'Edit tags & details',
            onTap: close(
              () => Navigator.of(outer).push(EditSongScreen.route(song)),
            ),
          ),
        if (Platform.isAndroid && !song.isOnline)
          _Row(
            icon: Icons.notifications_active_rounded,
            label: 'Set as ringtone',
            onTap: close(
              () => Navigator.of(outer).push(RingtoneScreen.route(song)),
            ),
          ),
        // Apart, and the delete in red, so they aren't tapped by mistake.
        Divider(
          indent: 16,
          endIndent: 16,
          height: 17,
          color: context.colors.onSurface.withValues(alpha: 0.1),
        ),
        _Row(
          icon: isHidden
              ? Icons.visibility_rounded
              : Icons.visibility_off_rounded,
          label: isHidden ? 'Show in library' : 'Hide song',
          onTap: close(
            () => isHidden
                ? ref.read(hiddenSongsProvider.notifier).show([song.path])
                : hideSongs(outer, ref, [song]),
          ),
        ),
        if (!song.isOnline)
          _Row(
            icon: Icons.delete_outline_rounded,
            label: 'Delete from device',
            color: context.colors.error,
            onTap: close(() => deleteSongs(outer, ref, [song])),
          )
        else if (isSaved)
          _Row(
            icon: Icons.remove_circle_outline_rounded,
            label: 'Remove from library',
            color: context.colors.error,
            onTap: close(
              () => ref.read(songRepositoryProvider).delete([song.path]),
            ),
          ),
      ],
    );
  }
}

/// One of the big buttons across the top of the menu: icon over a label.
class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: context.colors.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(Radii.medium),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Column(
              children: [
                Icon(icon),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A plain row of the menu.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      iconColor: color,
      textColor: color,
      leading: Icon(icon),
      title: Text(label, style: Theme.of(context).textTheme.bodyLarge),
      onTap: onTap,
    );
  }
}

/// YouTube songs join the library before they can be a favorite or go in
/// a playlist, so they're still there next time.
Future<void> keepOnlineSongs(WidgetRef ref, Iterable<Song> songs) async {
  final repo = ref.read(songRepositoryProvider);
  for (final song in songs) {
    if (song.isOnline) await repo.saveOnline(song);
  }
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
                    leading: CoverArt(
                      coverPath: playlist.coverPath,
                      title: playlist.name,
                      size: 52,
                    ),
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

  await keepOnlineSongs(ref, songs);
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
