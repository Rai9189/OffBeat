import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';
import '../models/song.dart';
import '../providers/replay_provider.dart';
import '../services/share_image.dart';
import '../widgets/cover_art.dart';
import '../widgets/cover_backdrop.dart';
import '../widgets/mesh_backdrop.dart';

/// A month's or year's listening told as full-screen cards, one number at a
/// time. Each card moves on by itself; tap the right side to skip ahead,
/// the left side to go back, hold to pause.
class ReplayScreen extends ConsumerStatefulWidget {
  const ReplayScreen({super.key, required this.period});

  final ReplayPeriod period;

  static Route<void> route(ReplayPeriod period) => PageRouteBuilder(
    pageBuilder: (_, _, _) => ReplayScreen(period: period),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );

  @override
  ConsumerState<ReplayScreen> createState() => _ReplayScreenState();
}

class _ReplayScreenState extends ConsumerState<ReplayScreen>
    with SingleTickerProviderStateMixin {
  late final _timer =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _go(1);
        });
  int _card = 0;
  int _cardCount = 1;

  @override
  void initState() {
    super.initState();
    _timer.forward();
  }

  @override
  void dispose() {
    _timer.dispose();
    super.dispose();
  }

  void _go(int step) {
    final next = _card + step;
    if (next >= _cardCount) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _card = next.clamp(0, _cardCount - 1));
    _timer.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    // ← and → move between cards here, instead of seeking in the song.
    onKeyEvent: (node, event) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      final step = switch (event.logicalKey) {
        LogicalKeyboardKey.arrowRight => 1,
        LogicalKeyboardKey.arrowLeft => -1,
        _ => 0,
      };
      if (step == 0) return KeyEventResult.ignored;
      _go(step);
      return KeyEventResult.handled;
    },
    child: _story(context),
  );

  Widget _story(BuildContext context) {
    final replay = ref.watch(replayProvider(widget.period));
    if (replay == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Nothing played yet')),
      );
    }
    final cards = _cards(context, replay);
    _cardCount = cards.length;
    final card = _card.clamp(0, cards.length - 1);

    final backdrop = MeshBackdrop(
      coverPath: replay.topSongs.first.$1.coverPath,
    );
    final story = LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) =>
            _go(details.localPosition.dx < box.maxWidth / 3 ? -1 : 1),
        onLongPressStart: (_) => _timer.stop(),
        onLongPressEnd: (_) => _timer.forward(),
        child: Stack(
          children: [
            Positioned.fill(child: backdrop),
            SafeArea(
              child: Column(
                children: [
                  // One bar per card, the current one filling up.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
                    child: Row(
                      children: [
                        for (var i = 0; i < cards.length; i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: AnimatedBuilder(
                                animation: _timer,
                                builder: (context, _) =>
                                    LinearProgressIndicator(
                                      value: i < card
                                          ? 1
                                          : i == card
                                          ? _timer.value
                                          : 0,
                                      minHeight: 3,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                              ),
                            ),
                          ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: context.motion(
                        const Duration(milliseconds: 400),
                      ),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween(
                            begin: 0.96,
                            end: 1.0,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: KeyedSubtree(
                        key: ValueKey(card),
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          // A card shrinks to fit rather than spilling over
                          // when the phone's text is set large.
                          child: LayoutBuilder(
                            builder: (context, box) => Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: SizedBox(
                                  width: box.maxWidth,
                                  child: cards[card],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final size = MediaQuery.sizeOf(context);
    if (size.width <= size.height || size.width < 700) {
      return Scaffold(body: story);
    }
    // A wide window: the story in a tall frame in the middle, as stories
    // show on a computer, its colors dimmed around it, with buttons beside
    // it for the mouse.
    return Scaffold(
      body: Stack(
        children: [
          // Still, unlike the story's own: one moving backdrop is enough.
          Positioned.fill(
            child: CoverBackdrop(
              coverPath: replay.topSongs.first.$1.coverPath,
              fullScreen: true,
            ),
          ),
          Positioned.fill(
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
          ),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'Previous',
                      iconSize: 28,
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: card == 0 ? null : () => _go(-1),
                    ),
                    const SizedBox(width: 24),
                    AspectRatio(
                      aspectRatio: 9 / 16,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.large),
                        child: MediaQuery.removePadding(
                          context: context,
                          removeTop: true,
                          child: story,
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    IconButton.filledTonal(
                      tooltip: card == cards.length - 1 ? 'Close' : 'Next',
                      iconSize: 28,
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: () => _go(1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The closing card, to share as a picture.
  final _summary = GlobalKey();

  /// A picture of your own music on every card, the top song last but one,
  /// then a summary to share.
  List<Widget> _cards(BuildContext context, Replay replay) {
    final text = Theme.of(context).textTheme;
    final colors = context.colors;
    final muted = colors.onSurfaceVariant;
    final (topSong, topPlays) = replay.topSongs.first;
    final time = _time(replay.time);

    Widget title(String words) =>
        Text(words, textAlign: TextAlign.center, style: text.titleLarge);
    Widget big(String words) => Text(
      words,
      textAlign: TextAlign.center,
      style: text.displayMedium?.copyWith(
        color: colors.primary,
        fontWeight: FontWeight.w800,
      ),
    );
    Widget quiet(String words) => Text(
      words,
      textAlign: TextAlign.center,
      style: text.titleMedium?.copyWith(color: muted),
    );
    final facts = [
      _plays(replay.plays),
      _count(replay.songCount, 'song'),
      if (replay.artistCount > 0) _count(replay.artistCount, 'artist'),
      if (replay.days > 0) _count(replay.days, 'day'),
    ].join(' · ');

    return [
      // Opener: the covers you played most, then the time.
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Collage(songs: [for (final (song, _) in replay.topSongs) song]),
          const SizedBox(height: 28),
          title('Your ${replay.label} Replay'),
          const SizedBox(height: 8),
          big(time),
          const SizedBox(height: 8),
          quiet(facts),
        ],
      ),
      // When you listen, once there are a few days to tell.
      if (replay.days >= 3)
        _Clock(byHour: replay.byHour, byWeekday: replay.byWeekday),
      if (replay.topArtist case (final artist, final plays))
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            title('Your top artist'),
            const SizedBox(height: 24),
            CoverArt(
              coverPath: replay.topArtistCover,
              title: artist,
              size: 200,
              borderRadius: 100,
            ),
            const SizedBox(height: 24),
            Text(
              artist,
              textAlign: TextAlign.center,
              style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            quiet(
              '${_plays(plays)} · ${_count(replay.topArtistSongs, 'song')}',
            ),
          ],
        ),
      if (replay.topSongs.length > 1)
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title('Your top songs'),
            const SizedBox(height: 16),
            for (final (i, (song, plays)) in replay.topSongs.indexed)
              _SongRow(rank: i + 1, song: song, detail: _plays(plays)),
          ],
        ),
      if (replay.newSongs.isNotEmpty)
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: title('New to you')),
            const SizedBox(height: 4),
            Center(
              child: quiet(
                '${_count(replay.newSongs.length, 'song')} you played '
                'for the first time',
              ),
            ),
            const SizedBox(height: 16),
            for (final song in replay.newSongs.take(4))
              _SongRow(song: song, detail: song.artist),
          ],
        ),
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          title('Your song of ${replay.label}'),
          const SizedBox(height: 24),
          CoverArt(
            coverPath: topSong.coverPath,
            title: topSong.title,
            artist: topSong.artist,
            size: 220,
            borderRadius: Radii.large,
          ),
          const SizedBox(height: 24),
          Text(
            topSong.title,
            textAlign: TextAlign.center,
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          quiet('${topSong.artist} · ${_plays(topPlays)}'),
        ],
      ),
      // The summary, one picture to share.
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Summary(shotKey: _summary, replay: replay, time: time, facts: facts),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () {
              _timer.stop();
              shareBoundaryImage(
                _summary,
                fileName: 'offbeat-replay.png',
                text: 'My ${replay.label} on OffBeat',
              );
            },
            icon: const Icon(Icons.ios_share_rounded),
            label: const Text('Share'),
          ),
        ],
      ),
    ];
  }
}

String _time(Duration time) {
  final hours = time.inHours;
  final minutes = time.inMinutes % 60;
  return hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m';
}

String _count(int n, String noun) => '$n ${n == 1 ? noun : '${noun}s'}';

/// Up to four covers in a square, the ones played most.
class _Collage extends StatelessWidget {
  const _Collage({required this.songs});

  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    const size = 220.0;
    const gap = 6.0;
    final shown = songs.take(4).toList();
    if (shown.length < 4) {
      return CoverArt(
        coverPath: shown.first.coverPath,
        title: shown.first.title,
        artist: shown.first.artist,
        size: size,
        borderRadius: Radii.large,
      );
    }
    const tile = (size - gap) / 2;
    return SizedBox.square(
      dimension: size,
      child: Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final song in shown)
            CoverArt(
              coverPath: song.coverPath,
              title: song.title,
              artist: song.artist,
              size: tile,
              borderRadius: Radii.medium,
            ),
        ],
      ),
    );
  }
}

/// When you listen: plays by hour of the day, and by weekday, the busiest
/// in the accent; with a name for the habit.
class _Clock extends StatelessWidget {
  const _Clock({required this.byHour, required this.byWeekday});

  final List<int> byHour;
  final List<int> byWeekday;

  static String _habit(int hour) => switch (hour) {
    >= 22 || < 4 => 'A night listener',
    >= 4 && < 10 => 'An early listener',
    >= 10 && < 17 => 'A daytime listener',
    _ => 'An evening listener',
  };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.colors.onSurfaceVariant;
    var peak = 0;
    for (var h = 1; h < 24; h++) {
      if (byHour[h] > byHour[peak]) peak = h;
    }
    final hour = '${peak.toString().padLeft(2, '0')}:00';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _habit(peak),
          textAlign: TextAlign.center,
          style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'You listen most around $hour',
          textAlign: TextAlign.center,
          style: text.titleMedium?.copyWith(color: muted),
        ),
        const SizedBox(height: 28),
        _Bars(
          values: byHour,
          height: 120,
          labels: const {0: '0', 6: '6', 12: '12', 18: '18'},
        ),
        const SizedBox(height: 32),
        _Bars(
          values: byWeekday,
          height: 80,
          labels: const {
            0: 'M', 1: 'T', 2: 'W', 3: 'T', 4: 'F', 5: 'S', 6: 'S', //
          },
        ),
      ],
    );
  }
}

/// A small bar chart: bars to the same scale, the highest in the accent,
/// and labels under the bars that have one.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.values,
    required this.height,
    required this.labels,
  });

  final List<int> values;
  final double height;
  final Map<int, String> labels;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final most = values.fold(0, (a, b) => b > a ? b : a);
    // Only the first busiest bar is lit, even when others tie with it.
    final peak = most == 0 ? -1 : values.indexOf(most);
    return Column(
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, value) in values.indexed)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                    child: Container(
                      // A sliver even for none, so the row reads as a scale.
                      height: most == 0
                          ? 2
                          : (value / most * height).clamp(2, height),
                      decoration: BoxDecoration(
                        color: i == peak
                            ? colors.primary
                            : colors.onSurface.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Text(
                  labels[i] ?? '',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.visible,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A song in a ranked or plain list on a card.
class _SongRow extends StatelessWidget {
  const _SongRow({this.rank, required this.song, required this.detail});

  final int? rank;
  final Song song;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          if (rank != null)
            SizedBox(width: 28, child: Text('$rank', style: text.titleLarge)),
          CoverArt(
            coverPath: song.coverPath,
            title: song.title,
            artist: song.artist,
            size: 52,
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
                  style: text.titleMedium,
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The last card: the period on one picture to share. The top song's
/// cover, softened, fills the back, so every month's picture has its own
/// colors; on it the top covers, the time, the top five and the top artist.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.shotKey,
    required this.replay,
    required this.time,
    required this.facts,
  });

  /// What the shared picture is taken of: inside the rounded corners, so
  /// the picture's corners are the card's, not see-through (chat apps
  /// turn those white).
  final GlobalKey shotKey;
  final Replay replay;
  final String time;
  final String facts;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final accent = context.colors.primary;
    final (topSong, _) = replay.topSongs.first;
    final covers = replay.topSongs.take(3).toList();
    Widget label(String words) => Text(
      words.toUpperCase(),
      style: text.labelSmall?.copyWith(
        color: OffBeatColors.textSecondary,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.4,
      ),
    );

    return MediaQuery.withNoTextScaling(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.large),
        child: RepaintBoundary(
          key: shotKey,
          child: SizedBox(
            width: 340,
            child: Stack(
              children: [
                // The top cover, decoded tiny and stretched: soft, in its
                // own colors, as behind Now Playing.
                Positioned.fill(
                  child: topSong.coverPath == null
                      ? const ColoredBox(color: OffBeatColors.ink)
                      : Image(
                          image: coverImage(topSong.coverPath!, width: 10),
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.high,
                          errorBuilder: (_, _, _) =>
                              const ColoredBox(color: OffBeatColors.ink),
                        ),
                ),
                Positioned.fill(
                  child: ColoredBox(
                    color: OffBeatColors.ink.withValues(alpha: 0.62),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          SvgPicture.asset(
                            'assets/logo/offbeat.svg',
                            width: 18,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'OffBeat',
                            style: text.labelLarge?.copyWith(
                              color: OffBeatColors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          label('${replay.label} Replay'),
                        ],
                      ),
                      const SizedBox(height: 20),
                      // The top covers side by side, the first largest.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final (i, (song, _)) in covers.indexed) ...[
                            if (i > 0) const SizedBox(width: 8),
                            CoverArt(
                              coverPath: song.coverPath,
                              title: song.title,
                              artist: song.artist,
                              size: i == 0 ? 132 : 76,
                              borderRadius: Radii.medium,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 22),
                      label('Time listened'),
                      Text(
                        time,
                        style: text.displaySmall?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        facts,
                        style: text.bodySmall?.copyWith(
                          color: OffBeatColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      label('Top songs'),
                      const SizedBox(height: 8),
                      for (final (i, (song, _))
                          in replay.topSongs.take(5).indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 20,
                                child: Text(
                                  '${i + 1}',
                                  style: text.titleSmall?.copyWith(
                                    color: accent,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              CoverArt(
                                coverPath: song.coverPath,
                                title: song.title,
                                artist: song.artist,
                                size: 34,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      song.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.bodyMedium?.copyWith(
                                        color: OffBeatColors.textPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      song.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.bodySmall?.copyWith(
                                        color: OffBeatColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (replay.topArtist case (
                        final artist,
                        final plays,
                      )) ...[
                        const SizedBox(height: 16),
                        label('Top artist'),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            CoverArt(
                              coverPath: replay.topArtistCover,
                              title: artist,
                              size: 44,
                              borderRadius: 22,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.titleMedium?.copyWith(
                                      color: OffBeatColors.textPrimary,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    _plays(plays),
                                    style: text.bodySmall?.copyWith(
                                      color: OffBeatColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A Replay card on Home: the period, the time listened, the top cover.
class ReplayCard extends ConsumerWidget {
  const ReplayCard({super.key, required this.period});

  final ReplayPeriod period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final replay = ref.watch(replayProvider(period));
    if (replay == null) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final hours = replay.time.inHours;
    final minutes = replay.time.inMinutes % 60;
    return Material(
      color: context.colors.surfaceContainer,
      borderRadius: BorderRadius.circular(Radii.large),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(
          context,
          rootNavigator: true,
        ).push(ReplayScreen.route(period)),
        child: Stack(
          children: [
            Positioned.fill(
              child: MeshBackdrop(
                coverPath: replay.topSongs.first.$1.coverPath,
                moving: false,
              ),
            ),
            // Wide cards (a laptop) show the month's top songs beside the
            // numbers, and who topped it, so the card isn't a lone figure.
            LayoutBuilder(
              builder: (context, box) {
                // As many covers as leave the words room for "December"
                // on one line: they went down to a letter a line.
                const words = 190.0;
                final fit = ((box.maxWidth - 32 - words) / 104).floor();
                final covers = [
                  for (final (song, _) in replay.topSongs.take(fit.clamp(0, 3)))
                    song,
                ];
                final roomy = covers.length == 3;
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Replay', style: text.labelLarge),
                            Text(
                              replay.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              hours > 0
                                  ? '${hours}h ${minutes}m'
                                  : '${minutes}m',
                              style: text.headlineSmall?.copyWith(
                                color: context.colors.primary,
                              ),
                            ),
                            Text(
                              [
                                '${replay.songCount} songs',
                                if (roomy && replay.topArtist != null)
                                  'Top: ${replay.topArtist!.$1}',
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodyMedium?.copyWith(
                                color: context.colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      for (final (i, song) in covers.indexed)
                        Padding(
                          padding: EdgeInsets.only(left: i == 0 ? 12 : 8),
                          child: CoverArt(
                            coverPath: song.coverPath,
                            title: song.title,
                            artist: song.artist,
                            size: 96,
                            borderRadius: Radii.medium,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

String _plays(int count) => '$count ${count == 1 ? 'play' : 'plays'}';
