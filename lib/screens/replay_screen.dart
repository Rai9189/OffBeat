import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/replay_provider.dart';
import '../widgets/cover_art.dart';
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
  Widget build(BuildContext context) {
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

    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => _go(
          details.globalPosition.dx < MediaQuery.sizeOf(context).width / 3
              ? -1
              : 1,
        ),
        onLongPressStart: (_) => _timer.stop(),
        onLongPressEnd: (_) => _timer.forward(),
        child: Stack(
          children: [
            Positioned.fill(
              child: MeshBackdrop(
                coverPath: replay.topSongs.first.$1.coverPath,
              ),
            ),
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
  }

  /// Small numbers first, the top song last, like a reveal.
  List<Widget> _cards(BuildContext context, Replay replay) {
    final text = Theme.of(context).textTheme;
    final muted = context.colors.onSurfaceVariant;
    final (topSong, topPlays) = replay.topSongs.first;
    final hours = replay.time.inHours;
    final minutes = replay.time.inMinutes % 60;

    Widget lines(String above, String big, String below) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(above, textAlign: TextAlign.center, style: text.titleLarge),
        const SizedBox(height: 16),
        Text(
          big,
          textAlign: TextAlign.center,
          style: text.displayMedium?.copyWith(color: context.colors.primary),
        ),
        const SizedBox(height: 16),
        Text(
          below,
          textAlign: TextAlign.center,
          style: text.titleMedium?.copyWith(color: muted),
        ),
      ],
    );

    return [
      lines(
        'Your ${replay.label} Replay',
        hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m',
        'of music, about ${_plays(replay.plays)}',
      ),
      lines(
        'You played',
        '${replay.songCount}',
        replay.songCount == 1 ? 'song' : 'different songs',
      ),
      if (replay.topArtist case (final artist, final plays))
        lines('Your top artist', artist, _plays(plays)),
      if (replay.topSongs.length > 1)
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your top songs', style: text.titleLarge),
            const SizedBox(height: 16),
            for (final (i, (song, plays)) in replay.topSongs.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: Text('${i + 1}', style: text.titleLarge),
                    ),
                    CoverArt(
                      coverPath: song.coverPath,
                      title: song.title,
                      artist: song.artist,
                      size: 48,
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
                            '${song.artist} · ${_plays(plays)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Your song of ${replay.label}', style: text.titleLarge),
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
            style: text.headlineSmall,
          ),
          Text(
            '${topSong.artist} · ${_plays(topPlays)}',
            style: text.titleMedium?.copyWith(color: muted),
          ),
        ],
      ),
    ];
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
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Replay', style: text.labelLarge),
                  Text(replay.label, style: text.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m',
                    style: text.headlineSmall?.copyWith(
                      color: context.colors.primary,
                    ),
                  ),
                  Text(
                    '${replay.songCount} songs',
                    style: text.bodyMedium?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _plays(int count) => '$count ${count == 1 ? 'play' : 'plays'}';
