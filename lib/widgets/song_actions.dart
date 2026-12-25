import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/trash_provider.dart';
import '../screens/album_screen.dart';
import '../screens/edit_song_screen.dart';
import '../screens/ringtone_screen.dart';
import '../screens/trash_screen.dart';
import '../providers/playlist_provider.dart';
import '../screens/playlists_screen.dart';
import 'cover_art.dart';
import 'glass.dart';
import 'song_tile.dart';
import 'dialogs.dart';
import 'toast.dart';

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
  VoidCallback? onRemoveFromPlaylist,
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
      child: _SongMenu(
        song: song,
        close: close,
        actionsContext: context,
        actionsRef: ref,
        compact: context.isWideLayout,
        onRemoveFromPlaylist: onRemoveFromPlaylist,
      ),
    );
  }

  if (!context.isWideLayout) {
    return showGlassSheet<void>(
      context: context,
      builder: (sheetContext) =>
          SingleChildScrollView(child: menu(sheetContext)),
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
        alignment: at != null ? Alignment.topLeft : Alignment.topRight,
        child: child,
      ),
    ),
    pageBuilder: (menuContext, _, _) {
      final screen = MediaQuery.sizeOf(menuContext);
      // Opens downward unless there's clearly more room above, so the
      // whole menu shows without scrolling.
      final roomBelow = screen.height - anchor.bottom;
      final below = roomBelow >= 360 || roomBelow >= anchor.top;
      return Stack(
        children: [
          Positioned(
            // A right click opens the menu to the right of the pointer,
            // as desktop menus do (to its left near the window's edge);
            // the ⋮ button's menu hangs to its left, under the button.
            left: at != null && anchor.left + _menuWidth <= screen.width - 8
                ? anchor.left
                : null,
            right: at != null && anchor.left + _menuWidth <= screen.width - 8
                ? null
                : screen.width - anchor.right,
            top: below ? anchor.bottom : null,
            bottom: below ? null : screen.height - anchor.top,
            width: _menuWidth,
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
                      padding: const EdgeInsets.symmetric(vertical: 6),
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

/// Width of the laptop's song menu.
const _menuWidth = 260.0;

/// The menu's rows: the song with its heart, the three actions used most as
/// tiles, then the rest, with the ones that remove things apart at the end.
/// [compact] (the laptop): short rows only, like a desktop context menu.
class _SongMenu extends ConsumerWidget {
  const _SongMenu({
    required this.song,
    required this.close,
    required this.actionsContext,
    required this.actionsRef,
    this.compact = false,
    this.onRemoveFromPlaylist,
  });

  final bool compact;

  /// Set inside a playlist: adds "Remove from playlist".
  final VoidCallback? onRemoveFromPlaylist;

  final Song song;
  final VoidCallback Function(void Function() action) close;

  /// Where the actions run from: it stays when the menu closes.
  final BuildContext actionsContext;

  /// The ref of the same place. The menu's own one goes with the menu, so
  /// an action run after it closed (delete, hide) couldn't use it.
  final WidgetRef actionsRef;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorite = ref.watch(isFavoriteProvider(song.path));
    final isHidden = ref.watch(hiddenSongsProvider).contains(song.path);
    final outer = actionsContext;
    final outerRef = actionsRef;
    // Short rows on the laptop, as in a desktop menu.
    return ListTileTheme.merge(
      dense: compact ? true : null,
      visualDensity: compact ? VisualDensity.compact : null,
      minVerticalPadding: compact ? 0 : null,
      minTileHeight: compact ? 36 : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            dense: compact,
            contentPadding: EdgeInsets.only(left: compact ? 12 : 16, right: 8),
            leading: CoverArt(
              coverPath: song.coverPath,
              title: song.title,
              artist: song.artist,
              size: compact ? 36 : 48,
            ),
            title: SongTitle(song: song, maxLines: compact ? 1 : 2),
            subtitle: Text(
              song.details,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.colors.onSurfaceVariant),
            ),
            // Stays open, so the heart filling in shows it worked.
            trailing: IconButton(
              tooltip: isFavorite
                  ? 'Remove from favorites'
                  : 'Add to favorites',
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
                await ref
                    .read(songRepositoryProvider)
                    .setFavorite(song.path, !isFavorite);
              },
            ),
          ),
          if (compact) ...[
            Divider(
              height: 9,
              color: context.colors.onSurface.withValues(alpha: 0.1),
            ),
            _Row(
              icon: Icons.playlist_play_outlined,
              label: 'Play next',
              onTap: close(() => playNext(outer, outerRef, [song])),
            ),
            _Row(
              icon: Icons.playlist_add_outlined,
              label: 'Add to queue',
              onTap: close(() => addToQueue(outer, outerRef, [song])),
            ),
            _Row(
              icon: Icons.library_add_outlined,
              label: 'Add to playlist',
              onTap: close(() => showAddToPlaylist(outer, outerRef, [song])),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  _Tile(
                    icon: Icons.playlist_play_outlined,
                    label: 'Play next',
                    onTap: close(() => playNext(outer, outerRef, [song])),
                  ),
                  const SizedBox(width: 8),
                  _Tile(
                    icon: Icons.playlist_add_outlined,
                    label: 'Add to queue',
                    onTap: close(() => addToQueue(outer, outerRef, [song])),
                  ),
                  const SizedBox(width: 8),
                  _Tile(
                    icon: Icons.library_add_outlined,
                    label: 'Playlist',
                    onTap: close(
                      () => showAddToPlaylist(outer, outerRef, [song]),
                    ),
                  ),
                ],
              ),
            ),
          if (song.album case final album? when album.trim().isNotEmpty)
            _Row(
              icon: Icons.album_outlined,
              label: 'Go to album',
              onTap: close(
                () => Navigator.of(outer).push(AlbumScreen.route(album.trim())),
              ),
            ),
          if (song.artist != Song.unknownArtist)
            _Row(
              icon: Icons.person_outlined,
              label: 'Go to artist',
              onTap: close(
                () => Navigator.of(outer).push(ArtistScreen.route(song.artist)),
              ),
            ),
          _Row(
            icon: Icons.edit_outlined,
            label: 'Edit tags & details',
            onTap: close(
              () => Navigator.of(outer).push(EditSongScreen.route(song)),
            ),
          ),
          if (Platform.isAndroid)
            _Row(
              icon: Icons.notifications_active_outlined,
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
          if (onRemoveFromPlaylist case final remove?)
            _Row(
              icon: Icons.playlist_remove_rounded,
              label: 'Remove from playlist',
              onTap: close(remove),
            ),
          _Row(
            icon: isHidden
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            label: isHidden ? 'Show in library' : 'Hide song',
            onTap: close(
              () => isHidden
                  ? outerRef.read(hiddenSongsProvider.notifier).show([
                      song.path,
                    ])
                  : hideSongs(outer, outerRef, [song]),
            ),
          ),
          _Row(
            icon: Icons.delete_outline_rounded,
            label: 'Delete from device',
            color: context.colors.error,
            onTap: close(() => deleteSongs(outer, outerRef, [song])),
          ),
          // Same bottom room as the other action sheets.
          if (!compact) const SizedBox(height: 8),
        ],
      ),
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
    // Height and icon size come from the theme, like every other list.
    return ListTile(
      iconColor: color,
      textColor: color,
      leading: Icon(icon),
      title: Text(
        label,
        style: ListTileTheme.of(context).dense ?? false
            ? Theme.of(context).textTheme.bodyMedium
            : Theme.of(context).textTheme.bodyLarge,
      ),
      onTap: onTap,
    );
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

/// Asks in a sheet that lists the songs, then moves their files to the
/// Trash, or only hides them when the user picks that instead.
Future<void> deleteSongs(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs,
) async {
  final choice = await showGlassSheet<_DeleteChoice>(
    context: context,
    builder: (sheetContext) => _DeleteSheet(songs: songs),
  );
  if (!context.mounted) return;
  if (choice == _DeleteChoice.hide) return hideSongs(context, ref, songs);
  if (choice != _DeleteChoice.delete) return;

  final messenger = ScaffoldMessenger.of(context);
  final trash = ref.read(trashProvider);
  try {
    final (:ids, :failed) = await trash.put(songs);
    showToast(
      messenger,
      failed == 0
          ? 'Moved ${_songCount(songs.length)} to the Trash'
          : "Couldn't delete ${_songCount(failed)}",
      actionLabel: ids.isEmpty ? null : 'Undo',
      onAction: ids.isEmpty
          ? null
          : () => restoreFromTrash(messenger, trash, ids),
    );
  } catch (error) {
    showToast(messenger, failureMessage("Couldn't delete.", error));
  }
}

String _songCount(int count) => '$count ${count == 1 ? 'song' : 'songs'}';

enum _DeleteChoice { delete, hide }

/// Names the songs about to go (three, then "+5 more"), with Move to Trash
/// and the safer "Hide from library instead", in thumb reach.
class _DeleteSheet extends StatelessWidget {
  const _DeleteSheet({required this.songs});

  final List<Song> songs;

  static const _shown = 3;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final count = _songCount(songs.length);
    void pick(_DeleteChoice? choice) => Navigator.of(context).pop(choice);
    final big = FilledButton.styleFrom(minimumSize: const Size.fromHeight(48));

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Delete $count from this ${Platform.isAndroid ? 'phone' : 'computer'}?',
            style: textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          for (final song in songs.take(_shown))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  CoverArt(
                    coverPath: song.coverPath,
                    title: song.title,
                    artist: song.artist,
                    size: 40,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall,
                        ),
                        Text(
                          song.artistLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (songs.length > _shown)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '+${songs.length - _shown} more',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'You can restore ${songs.length == 1 ? 'it' : 'them'} for '
            '$trashDays days, with favorites and playlists, from '
            'Settings › Library › Trash.',
            style: textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: big,
            onPressed: () => pick(_DeleteChoice.delete),
            child: const Text('Move to Trash'),
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            style: big,
            onPressed: () => pick(_DeleteChoice.hide),
            child: const Text('Hide from library instead'),
          ),
          const SizedBox(height: 4),
          TextButton(onPressed: () => pick(null), child: const Text('Cancel')),
        ],
      ),
    );
  }
}

void _showMessage(BuildContext context, String text, {VoidCallback? undo}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      toast(text, actionLabel: undo == null ? null : 'Undo', onAction: undo),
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

  final chosenId = await showGlassSheet<int>(
    context: context,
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

  final repo = ref.read(playlistRepositoryProvider);
  var added = 0;
  for (final song in songs) {
    if (await repo.addSong(playlistId, song.path)) added++;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      toast(switch (added) {
        0 => 'Already in this playlist',
        _ when songs.length == 1 => 'Added to playlist',
        _ => 'Added ${_songCount(added)} to playlist',
      }),
    );
}
