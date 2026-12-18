part of '../lyrics_view.dart';

/// Where the lyrics show, for a song without any: finds them online
/// (LRCLIB, or Google in the app) or opens the page to paste them, so the
/// Lyrics button always leads somewhere.
class NoLyricsView extends ConsumerWidget {
  const NoLyricsView({super.key, required this.song, this.inPanel = false});

  final Song song;

  /// Shown in the laptop's lyrics panel beside the pages: Paste my own
  /// opens among those pages, not over the whole window.
  final bool inPanel;

  Future<void> _find(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final editor = ref.read(songEditorProvider);
    final picked = await showLyricsSearch(
      context,
      searchQuery(
        song.artist == Song.unknownArtist ? '' : song.artist,
        song.title,
      ),
      songDuration: song.duration,
    );
    if (picked == null) return;
    const failed = _saveFailed;
    try {
      final saved = await editor.saveLyrics(song, picked);
      messenger.showSnackBar(
        toast(
          'Lyrics saved',
          actionLabel: 'Undo',
          onAction: () =>
              editor.saveLyrics(saved, '').catchError((Object error) {
                messenger.showSnackBar(toast(failed(error)));
                return saved;
              }),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(toast(failed(error)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lyrics_outlined, size: 40, color: colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text('No lyrics yet', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 20),
          FilledButton.tonalIcon(
            onPressed: () => _find(context, ref),
            icon: const Icon(Icons.manage_search_rounded),
            label: const Text('Find lyrics'),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () =>
                ((inPanel ? pagesNavigatorKey.currentState : null) ??
                        Navigator.of(context))
                    .push(EditSongScreen.route(song, openLyrics: true)),
            child: const Text('Paste my own'),
          ),
        ],
      ),
    );
  }
}
