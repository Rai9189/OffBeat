import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/theme.dart';
import '../core/utils/format_duration.dart';
import '../core/utils/friendly_error.dart';
import '../core/utils/problem_log.dart';
import '../models/song.dart';
import '../providers/download_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/sync_provider.dart';
import '../services/audio_permission.dart';
import '../services/downloader.dart';
import '../widgets/cover_art.dart';
import '../widgets/empty_state.dart';
import '../widgets/problem_details.dart';
import 'edit_song_screen.dart';

/// Laptop only: paste a link (YouTube, YouTube Music, SoundCloud, ...) or
/// search YouTube, and download the song into Music\OffBeat, tagged and
/// with a cover. Results on the left with their pictures; the downloads
/// on the right (above the results, in a narrow window). The phone copies
/// the songs from its Sync page.
class DownloadScreen extends ConsumerStatefulWidget {
  const DownloadScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const DownloadScreen());

  @override
  ConsumerState<DownloadScreen> createState() => _DownloadScreenState();
}

class _DownloadScreenState extends ConsumerState<DownloadScreen> {
  final _query = TextEditingController();
  Future<List<VideoResult>>? _results;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _go() {
    final text = _query.text.trim();
    if (text.isEmpty) return;
    // A link downloads straight away; anything else searches.
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(text)) {
      ref.read(downloadProvider.notifier).add(text, text);
      _query.clear();
      return;
    }
    setState(() => _results = ref.read(downloadProvider.notifier).search(text));
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(downloadProvider.select((s) => s.status));
    // Not wider than a long link needs: on a big monitor a box running
    // across the whole screen is hard to take in. In the middle, over the
    // results and "Find a song".
    final search = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: TextField(
            controller: _query,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _go(),
            decoration: InputDecoration(
              hintText: 'Paste a link, or search YouTube',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(
                tooltip: 'Go',
                icon: const Icon(Icons.arrow_forward_rounded),
                onPressed: _go,
              ),
            ),
          ),
        ),
      ),
    );
    final top = [
      SliverToBoxAdapter(child: search),
      if (status != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$status This happens once.',
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
    ];
    return Scaffold(
      // A page of the sidebar, like the tabs: no way back but the sidebar.
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Download'),
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          // Side by side when there's room for both.
          if (box.maxWidth >= 900) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: CustomScrollView(slivers: [...top, _resultSlivers()]),
                ),
                const VerticalDivider(width: 1),
                const SizedBox(width: 340, child: _Queue()),
              ],
            );
          }
          return CustomScrollView(
            slivers: [
              ...top,
              const SliverToBoxAdapter(child: _Queue(inline: true)),
              _resultSlivers(),
            ],
          );
        },
      ),
    );
  }

  Widget _resultSlivers() {
    final results = _results;
    if (results == null) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          icon: Icons.download_rounded,
          title: 'Find a song',
          hint:
              'Paste a link from YouTube, SoundCloud and many other sites, '
              'or search YouTube.',
        ),
      );
    }
    return FutureBuilder(
      future: results,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        if (snapshot.hasError) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.wifi_off_outlined,
              title: "Couldn't search",
              hint: errorReason(snapshot.error!) ?? 'Try again.',
              action: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: _go,
                    child: const Text('Try again'),
                  ),
                  TextButton(
                    onPressed: () => showProblemDetails(
                      context,
                      problemDetails(snapshot.error!),
                    ),
                    child: const Text('Details'),
                  ),
                ],
              ),
            ),
          );
        }
        final videos = snapshot.data!;
        if (videos.isEmpty) {
          return const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.search_off_rounded,
              title: 'Nothing found',
              hint: 'Try other words, or paste a link.',
            ),
          );
        }
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
          sliver: SliverList.builder(
            itemCount: videos.length,
            // Under the search box: as wide, and in the middle too.
            itemBuilder: (context, index) => Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 916),
                child: _Result(video: videos[index]),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One video found: its picture (opens it on YouTube), title, channel,
/// whether it's just the song, and Download, or Download & edit in ⋮.
class _Result extends ConsumerWidget {
  const _Result({required this.video});

  final VideoResult video;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final added = ref.watch(
      downloadProvider.select((s) => s.jobs.any((j) => j.url == video.url)),
    );
    void download({bool edit = false}) => ref
        .read(downloadProvider.notifier)
        .add(video.url, video.title, thumbnail: video.thumbnail, edit: edit);
    final audio = isAudioOnly(video);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          Tooltip(
            message: 'Open on YouTube',
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.medium),
              onTap: () => openUrl(video.url),
              child: _Thumbnail(
                url: video.thumbnail,
                width: 168,
                duration: video.duration,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  video.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  video.channel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                _Label(
                  audio ? 'Audio' : 'Video',
                  tooltip: audio
                      ? 'Just the song'
                      : 'A video: may have an intro or other sounds',
                  strong: audio,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          added
              ? FilledButton.tonalIcon(
                  onPressed: null,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Added'),
                )
              : FilledButton.tonalIcon(
                  onPressed: download,
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Download'),
                ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                enabled: !added,
                value: () => download(edit: true),
                child: const ListTile(
                  leading: Icon(Icons.edit_note_rounded),
                  title: Text('Download & edit'),
                ),
              ),
              PopupMenuItem(
                value: () => openUrl(video.url),
                child: const ListTile(
                  leading: Icon(Icons.open_in_new_rounded),
                  title: Text('Open on YouTube'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The downloads, newest first: on the right, or above the results when
/// [inline] in a narrow window.
class _Queue extends ConsumerWidget {
  const _Queue({this.inline = false});

  final bool inline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(downloadProvider.select((s) => s.jobs));
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final finished = jobs.where((j) => j.done || j.failed).toList();
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Downloads',
              style: textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          if (finished.isNotEmpty)
            TextButton(
              onPressed: () {
                final downloads = ref.read(downloadProvider.notifier);
                for (final job in finished) {
                  downloads.remove(job);
                }
              },
              child: const Text('Clear finished'),
            ),
        ],
      ),
    );
    if (inline) {
      if (jobs.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          for (final job in jobs) _JobTile(job: job),
          const Divider(height: 24),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(
          child: jobs.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'Songs you download show here.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                )
              : ListView(
                  children: [for (final job in jobs) _JobTile(job: job)],
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Songs go to ${ref.watch(inboxProvider)}. On the phone, copy '
            'them from Settings › Sync.',
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// One download: waiting, its progress, Play and Edit once done, or why it
/// failed with Try again.
class _JobTile extends ConsumerWidget {
  const _JobTile({required this.job});

  final DownloadJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final downloads = ref.read(downloadProvider.notifier);
    final file = job.file;
    final quiet = textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);

    final saved = file == null
        ? null
        : ref.watch(
            allSongsProvider.select(
              (songs) => songs.value
                  ?.where((song) => p.equals(song.path, file))
                  .firstOrNull,
            ),
          );
    Future<void> withSong(void Function(Song song) use) async {
      final song = await downloads.songAt(file!);
      if (song != null) use(song);
    }

    final Widget status = switch (job) {
      DownloadJob(:final error?) => Text(
        error,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: textTheme.bodySmall?.copyWith(color: colors.error),
      ),
      DownloadJob(done: true) => Text('Saved · in your library', style: quiet),
      DownloadJob(waiting: true) => Text('Waiting', style: quiet),
      DownloadJob(:final progress) => Row(
        children: [
          Expanded(
            child: LinearProgressIndicator(
              // Unknown at first, while yt-dlp looks the video up.
              value: progress == 0 ? null : progress,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            progress == null || progress == 0
                ? ''
                : '${(progress * 100).round()}%',
            style: quiet?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Once saved it's a song of the library: its own cover, as
          // everywhere else.
          if (saved != null)
            CoverArt(
              coverPath: saved.coverPath,
              title: saved.title,
              artist: saved.artist,
              size: 56,
            )
          else
            _Thumbnail(url: job.thumbnail, width: 72),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file == null ? job.title : p.basenameWithoutExtension(file),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                status,
                if (job.done)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 4,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => withSong(
                            (song) => ref.read(audioHandlerProvider).playQueue([
                              song,
                            ], 0),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Play'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => withSong(
                            (song) =>
                                Navigator.of(context)
                                    .push(EditSongScreen.route(song)),
                          ),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Edit'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (job.details case final details? when job.failed)
            IconButton(
              tooltip: 'Details',
              icon: const Icon(Icons.info_outline_rounded),
              onPressed: () => showProblemDetails(context, details),
            ),
          if (job.failed)
            IconButton(
              tooltip: 'Try again',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => downloads.retry(job),
            ),
          IconButton(
            tooltip: job.done || job.failed ? 'Clear' : 'Stop',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => downloads.remove(job),
          ),
        ],
      ),
    );
  }
}

/// A video's picture at 16:9, rounded, with its length in the corner; a
/// plain tile until it loads or when there's none.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.url, required this.width, this.duration});

  final String? url;
  final double width;
  final Duration? duration;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          size: width / 5,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    final pixels = (width * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.medium),
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url case final url?)
              Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: pixels,
                errorBuilder: (_, _, _) => placeholder,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : placeholder,
              )
            else
              placeholder,
            if (duration case final duration?)
              Positioned(
                right: 4,
                bottom: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    child: Text(
                      formatDuration(duration),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "Audio" in the accent, "Video" quiet.
class _Label extends StatelessWidget {
  const _Label(this.text, {required this.tooltip, required this.strong});

  final String text;
  final String tooltip;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = strong ? colors.primary : colors.onSurfaceVariant;
    return Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: StadiumBorder(
            side: BorderSide(color: color.withValues(alpha: 0.5)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text(
            text,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: color),
          ),
        ),
      ),
    );
  }
}
