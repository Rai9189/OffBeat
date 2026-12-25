import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../providers/trash_provider.dart';
import '../services/storage/trash_repository.dart';
import '../widgets/cover_art.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/toast.dart';
import 'settings_screen.dart';

/// Songs deleted in the last weeks, from Settings → Library → Trash: put
/// them back, or delete them for good.
class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const TrashScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(trashedSongsProvider).value;
    final now = DateTime.now();
    return Scaffold(
      appBar: settingsAppBar('Trash', busy: false),
      body: songs == null
          ? const SizedBox.shrink()
          : songs.isEmpty
          ? const EmptyState(
              icon: Icons.delete_outline_rounded,
              title: 'The Trash is empty',
              hint: 'Songs you delete wait here for $trashDays days.',
            )
          : ListView.builder(
              // The heading, then one row per song.
              itemCount: songs.length + 1,
              padding: const EdgeInsets.only(bottom: 24),
              itemBuilder: (context, index) => settingsColumn(
                index == 0
                    ? _Heading(songs: songs)
                    : _TrashTile(trashed: songs[index - 1], now: now),
              ),
            ),
    );
  }
}

String _count(int count) => '$count ${count == 1 ? 'song' : 'songs'}';

/// How many, how big, and what to do with all of them.
class _Heading extends ConsumerWidget {
  const _Heading({required this.songs});

  final List<TrashedSong> songs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = songs.fold<int>(0, (sum, t) => sum + (t.song.size ?? 0));
    final ids = [for (final t in songs) t.id];
    final textTheme = Theme.of(context).textTheme;
    return Container(
      // The whole column, so it starts where the songs do.
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_count(songs.length)} · ${(bytes / (1 << 20)).ceil()} MB',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Restore brings a song back with its favorite, playlists and '
            'plays. After $trashDays days it is deleted for good.',
            style: textTheme.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonal(
                onPressed: () => _restore(context, ref, ids),
                child: const Text('Restore all'),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: context.colors.error,
                ),
                onPressed: () => _remove(
                  context,
                  ref,
                  ids,
                  title: 'Empty the Trash?',
                  confirm: 'Empty',
                ),
                child: const Text('Empty Trash'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrashTile extends ConsumerWidget {
  const _TrashTile({required this.trashed, required this.now});

  final TrashedSong trashed;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = trashed.song;
    final days = trashDaysLeft(trashed, now);
    return ListTile(
      leading: CoverArt(
        coverPath: song.coverPath,
        title: song.title,
        artist: song.artist,
        size: 44,
      ),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${song.artistLine} · '
        '${days <= 1 ? 'last day' : '$days days left'}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () => _restore(context, ref, [trashed.id]),
            child: Text('Restore', semanticsLabel: 'Restore ${song.title}'),
          ),
          IconButton(
            tooltip: 'Delete now',
            icon: const Icon(Icons.delete_forever_outlined),
            onPressed: () => _remove(
              context,
              ref,
              [trashed.id],
              title: 'Delete "${song.title}" for good?',
              confirm: 'Delete',
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _restore(BuildContext context, WidgetRef ref, List<int> ids) =>
    restoreFromTrash(
      ScaffoldMessenger.of(context),
      ref.read(trashProvider),
      ids,
    );

/// Puts songs back and says how it went; also a toast's Undo.
Future<void> restoreFromTrash(
  ScaffoldMessengerState messenger,
  Trash trash,
  List<int> ids,
) async {
  String message;
  try {
    final failed = await trash.restore(ids);
    message = failed == 0
        ? 'Restored ${_count(ids.length)}'
        : "Couldn't restore ${_count(failed)}. Is its folder still there?";
  } catch (error) {
    message = failureMessage("Couldn't restore.", error);
  }
  showToast(messenger, message);
}

Future<void> _remove(
  BuildContext context,
  WidgetRef ref,
  List<int> ids, {
  required String title,
  required String confirm,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final trash = ref.read(trashProvider);
  final sure = await showConfirmDialog(
    context,
    title: title,
    message: ids.length == 1
        ? "The file is removed from your storage. This can't be undone."
        : '${_count(ids.length)} are removed from your storage. '
              "This can't be undone.",
    confirmLabel: confirm,
  );
  if (!sure) return;
  String message;
  try {
    final failed = await trash.remove(ids);
    message = failed == 0
        ? 'Deleted ${_count(ids.length)}'
        : "Couldn't delete ${_count(failed)}";
  } catch (error) {
    message = failureMessage("Couldn't delete.", error);
  }
  showToast(messenger, message);
}
