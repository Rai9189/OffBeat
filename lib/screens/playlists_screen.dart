import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../models/playlist.dart';
import '../providers/database_provider.dart';
import '../providers/playlist_provider.dart';
import '../services/playlist_transfer.dart';
import '../widgets/cover_art.dart';
import '../widgets/dialogs.dart';
import 'playlist_detail_screen.dart';

class PlaylistsScreen extends ConsumerWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Playlists'),
        actions: [
          PopupMenuButton<_TransferAction>(
            tooltip: 'Export or import',
            onSelected: (action) => switch (action) {
              _TransferAction.export => _export(context, ref),
              _TransferAction.import => _import(context, ref),
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: _TransferAction.export,
                enabled: playlists.isNotEmpty,
                child: const Text('Export playlists'),
              ),
              const PopupMenuItem(
                value: _TransferAction.import,
                child: Text('Import playlists'),
              ),
            ],
          ),
        ],
      ),
      body: playlists.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'No playlists yet.\nCreate one, then long-press a song '
                      'to add it.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () => createPlaylist(context, ref),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('New playlist'),
                    ),
                  ],
                ),
              ),
            )
          // The last row creates a playlist, so no button floats over the
          // list and the mini player.
          : ListView.builder(
              itemCount: playlists.length + 1,
              itemBuilder: (context, index) => index < playlists.length
                  ? _PlaylistTile(playlist: playlists[index])
                  : ListTile(
                      leading: SizedBox.square(
                        dimension: 52,
                        child: Icon(
                          Icons.add_rounded,
                          color: context.colors.primary,
                        ),
                      ),
                      title: const Text('New playlist'),
                      onTap: () => createPlaylist(context, ref),
                    ),
            ),
    );
  }
}

enum _TransferAction { export, import }

/// Saves all playlists to a JSON file, e.g. to copy them to the laptop.
Future<void> _export(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final json = await PlaylistTransfer(ref.read(playlistRepositoryProvider))
        .exportJson();
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export playlists',
      fileName: 'offbeat-playlists.json',
      bytes: Uint8List.fromList(utf8.encode(json)),
      mimeType: 'application/json',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (saved != null) _show(messenger, 'Playlists exported');
  } catch (error) {
    _show(messenger, 'Export failed: $error');
  }
}

/// Reads a playlist file made by "Export playlists" on another device.
Future<void> _import(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Import playlists',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (files.isEmpty) return;

    final json = await files.first.xFile.readAsString();
    final library = await ref.read(songRepositoryProvider).getAll();
    final result = await PlaylistTransfer(ref.read(playlistRepositoryProvider))
        .importJson(json, library);

    _show(
      messenger,
      'Imported ${result.playlists} '
      '${result.playlists == 1 ? 'playlist' : 'playlists'} '
      '(${result.songs} songs'
      '${result.missing > 0 ? ', ${result.missing} not found on this device' : ''})',
    );
  } on FormatException catch (error) {
    _show(messenger, error.message);
  } catch (error) {
    _show(messenger, 'Import failed: $error');
  }
}

void _show(ScaffoldMessengerState messenger, String message) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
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

enum _PlaylistAction { rename, delete }

class _PlaylistTile extends ConsumerWidget {
  const _PlaylistTile({required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = playlist.songCount;

    return ListTile(
      leading: CoverArt(coverPath: playlist.coverPath, size: 52),
      title: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '$count ${count == 1 ? 'song' : 'songs'}',
        style: TextStyle(color: context.colors.onSurfaceVariant),
      ),
      onTap: () =>
          Navigator.of(context).push(PlaylistDetailScreen.route(playlist.id)),
      trailing: PopupMenuButton<_PlaylistAction>(
        tooltip: 'More',
        onSelected: (action) => switch (action) {
          _PlaylistAction.rename => renamePlaylist(context, ref, playlist),
          _PlaylistAction.delete => deletePlaylist(context, ref, playlist),
        },
        itemBuilder: (context) => const [
          PopupMenuItem(value: _PlaylistAction.rename, child: Text('Rename')),
          PopupMenuItem(value: _PlaylistAction.delete, child: Text('Delete')),
        ],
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
  final confirmed = await showConfirmDialog(
    context,
    title: 'Delete playlist?',
    message:
        '"${playlist.name}" will be deleted. The songs stay in your library.',
  );
  if (confirmed) {
    await ref.read(playlistRepositoryProvider).delete(playlist.id);
  }
  return confirmed;
}
