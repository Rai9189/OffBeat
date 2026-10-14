import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../models/playlist.dart';
import '../providers/database_provider.dart';
import '../providers/playlist_provider.dart';
import '../widgets/dialogs.dart';
import 'playlist_detail_screen.dart';

class PlaylistsScreen extends ConsumerWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Playlists')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => createPlaylist(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New playlist'),
      ),
      body: playlists.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No playlists yet.\nCreate one, then long-press a song to '
                  'add it.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: playlists.length,
              itemBuilder: (context, index) =>
                  _PlaylistTile(playlist: playlists[index]),
            ),
    );
  }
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
      leading: CircleAvatar(
        backgroundColor: context.colors.surfaceContainer,
        foregroundColor: context.colors.primary,
        child: const Icon(Icons.queue_music),
      ),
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
