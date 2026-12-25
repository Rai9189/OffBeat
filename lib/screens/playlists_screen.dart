import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../models/playlist.dart';
import '../providers/database_provider.dart';
import '../providers/restore_provider.dart';
import '../providers/playlist_provider.dart';
import '../services/playlist_transfer.dart';
import '../widgets/cover_art.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass.dart';
import 'album_screen.dart';
import 'playlist_detail_screen.dart';
import '../widgets/toast.dart';

class PlaylistsScreen extends ConsumerWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];

    final transfer = IconButton(
      tooltip: 'Export or import',
      icon: const Icon(Icons.more_vert_rounded),
      onPressed: () => showActionSheet(
        context,
        title: 'Playlists',
        subtitle: 'Copy them between your phone and laptop',
        actions: [
          (
            icon: Icons.file_upload_outlined,
            label: 'Export playlists',
            onTap: playlists.isEmpty
                ? null
                : () => exportPlaylists(context, ref),
            destructive: false,
          ),
          (
            icon: Icons.file_download_outlined,
            label: 'Import playlists',
            onTap: () => importPlaylists(context, ref),
            destructive: false,
          ),
        ],
      ),
    );

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // The grid scrolls under the glass top bar.
          SliverAppBar(
            pinned: true,
            title: const Text('Playlists'),
            backgroundColor: Colors.transparent,
            flexibleSpace: const Glass(),
            actions: [transfer],
          ),
          if (playlists.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.queue_music_outlined,
                title: 'No playlists yet',
                hint: 'Create one, then tap ⋮ next to a song to add it.',
                action: FilledButton.icon(
                  onPressed: () => createPlaylist(context, ref),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New playlist'),
                ),
              ),
            )
          else
            // Covers like Albums; New playlist first, where it's found.
            CoverGrid(
              itemCount: playlists.length + 1,
              maxCardWidth: 180,
              itemBuilder: (size, i) => i == 0
                  ? _NewPlaylistCard(size: size)
                  : _PlaylistCard(playlist: playlists[i - 1], size: size),
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
  }
}

/// Saves all playlists to a JSON file, e.g. to copy them to the laptop.
/// With [everything], also favorites, plays, hidden songs, romaji fixes
/// and settings: a full backup.
Future<void> exportPlaylists(
  BuildContext context,
  WidgetRef ref, {
  bool everything = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final json = await PlaylistTransfer(ref.read(databaseProvider))
        .exportJson(everything: everything);
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final saved = await FilePicker.saveFile(
      dialogTitle: everything ? 'Back up everything' : 'Export playlists',
      fileName: everything
          ? 'offbeat-backup-$today.json'
          : 'offbeat-playlists.json',
      bytes: Uint8List.fromList(utf8.encode(json)),
      mimeType: 'application/json',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (saved != null) {
      _show(messenger, everything ? 'Backup saved' : 'Playlists exported');
    }
  } catch (error) {
    _show(messenger, failureMessage("Couldn't save the file.", error));
  }
}

/// Reads a backup or playlist file made by OffBeat, here or elsewhere.
/// Only adds: nothing already here is removed.
Future<void> importPlaylists(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Restore from file',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (files.isEmpty) return;

    final json = await files.first.xFile.readAsString();
    _show(messenger, restoreMessage(await restoreJson(ref, json)));
  } on FormatException catch (error) {
    _show(messenger, error.message);
  } catch (error) {
    _show(messenger, failureMessage("Couldn't restore.", error));
  }
}

/// Merges a backup, playlist file or synced data into this device.
Future<ImportResult> restoreJson(WidgetRef ref, String json) =>
    ref.read(restorerProvider)(json);

void _show(ScaffoldMessengerState messenger, String message) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(toast(message));
}

/// Asks for a name and creates a playlist. Returns its id, or null.
Future<int?> createPlaylist(BuildContext context, WidgetRef ref) async {
  final name = await showNameDialog(
    context,
    title: 'New playlist',
    confirmLabel: 'Create',
  );
  if (name == null) return null;
  return ref.read(playlistRepositoryProvider).create(name);
}

/// A playlist in the grid: its cover, name and song count. A long press
/// (or right click) offers Rename and Delete.
class _PlaylistCard extends ConsumerWidget {
  const _PlaylistCard({required this.playlist, required this.size});

  final Playlist playlist;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = playlist.songCount;
    void actions() => showActionSheet(
      context,
      title: playlist.name,
      subtitle: '$count ${count == 1 ? 'song' : 'songs'}',
      actions: [
        (
          icon: Icons.edit_outlined,
          label: 'Rename',
          onTap: () => renamePlaylist(context, ref, playlist),
          destructive: false,
        ),
        (
          icon: Icons.delete_outline_rounded,
          label: 'Delete playlist',
          onTap: () => deletePlaylist(context, ref, playlist),
          destructive: true,
        ),
      ],
    );

    return _GridCard(
      size: size,
      cover: CoverArt(
        coverPath: playlist.coverPath,
        title: playlist.name,
        size: size,
        borderRadius: Radii.medium,
      ),
      title: playlist.name,
      subtitle: '$count ${count == 1 ? 'song' : 'songs'}',
      onTap: () =>
          Navigator.of(context).push(PlaylistDetailScreen.route(playlist.id)),
      onMore: actions,
    );
  }
}

class _NewPlaylistCard extends ConsumerWidget {
  const _NewPlaylistCard({required this.size});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _GridCard(
    size: size,
    cover: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(Radii.medium),
        border: Border.all(
          color: context.colors.onSurface.withValues(alpha: 0.12),
        ),
      ),
      child: Icon(Icons.add_rounded, size: 40, color: context.colors.primary),
    ),
    title: 'New playlist',
    subtitle: null,
    onTap: () => createPlaylist(context, ref),
  );
}

/// A square picture with one or two lines under it, the same size as the
/// album cards.
class _GridCard extends StatelessWidget {
  const _GridCard({
    required this.size,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onMore,
  });

  final double size;
  final Widget cover;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GestureDetector(
      // Else screen readers find a second, nameless button here.
      excludeFromSemantics: true,
      onSecondaryTap: onMore,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.medium),
        onTap: onTap,
        onLongPress: onMore,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cover,
            // Same spacing as the album cards, which size the grid's rows.
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleSmall,
            ),
            Text(
              subtitle ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> renamePlaylist(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  final name = await showNameDialog(
    context,
    title: 'Rename playlist',
    initialName: playlist.name,
  );
  if (name != null) {
    await ref.read(playlistRepositoryProvider).rename(playlist.id, name);
  }
}

/// Asks for confirmation, then deletes. Returns true when deleted.
Future<bool> deletePlaylist(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  // A very long name is cut, so the dialog stays small.
  final name = playlist.name.characters.length > 60
      ? '${playlist.name.characters.take(60)}…'
      : playlist.name;
  final confirmed = await showConfirmDialog(
    context,
    title: 'Delete playlist?',
    message: '"$name" will be deleted. The songs stay in your library.',
  );
  if (confirmed) {
    await ref.read(playlistRepositoryProvider).delete(playlist.id);
  }
  return confirmed;
}
