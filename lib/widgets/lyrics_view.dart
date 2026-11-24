import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import '../services/lyrics_loader.dart';

/// Synced lyrics: the current line is highlighted and kept in the middle;
/// tap a line to jump there. Plain lyrics are shown as scrollable text.
class LyricsView extends ConsumerStatefulWidget {
  const LyricsView({super.key, required this.lyrics});

  final Lyrics lyrics;

  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  static const _lineHeight = 72.0;
  final _scroll = ScrollController();
  int _current = -1;
  late final List<LyricLine> _lines = widget.lyrics.lines;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollTo(int index) {
    if (!_scroll.hasClients) return;
    final viewport = _scroll.position.viewportDimension;
    final target = index * _lineHeight - viewport / 2 + _lineHeight / 2;
    _scroll.animateTo(
      target.clamp(0, math.max(0.0, _scroll.position.maxScrollExtent)),
      duration: context.motion(const Duration(milliseconds: 500)),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    if (_lines.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          widget.lyrics.text,
          textAlign: TextAlign.center,
          style: textTheme.titleMedium?.copyWith(height: 1.6),
        ),
      );
    }

    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final current = currentLyricIndex(_lines, position);
    if (current != _current) {
      _current = current;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(current));
    }

    // Big, bold lines; the current one bright and full size, the others
    // dimmer, a little smaller, and more blurred the further they are.
    final noBlur = ref.watch(reduceBlurProvider);
    final style = textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w800,
      height: 1.2,
    );
    return ListView.builder(
      controller: _scroll,
      itemExtent: _lineHeight,
      itemCount: _lines.length,
      itemBuilder: (context, index) {
        final line = _lines[index];
        final distance = (index - current).abs().clamp(0, 4).toDouble();
        return InkWell(
          borderRadius: BorderRadius.circular(Radii.medium),
          onTap: () => ref.read(audioHandlerProvider).seek(line.time),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: distance),
            duration: context.motion(const Duration(milliseconds: 400)),
            curve: Curves.easeOutCubic,
            builder: (context, d, child) {
              final away = math.min(d, 1.0);
              Widget text = Transform.scale(
                scale: 1 - away * 0.06,
                alignment: Alignment.centerLeft,
                child: Text(
                  line.text.isEmpty ? '♪' : line.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: style?.copyWith(
                    color: context.colors.onSurface.withValues(
                      alpha: 1 - away * 0.65,
                    ),
                  ),
                ),
              );
              if (d > 0.05 && !noBlur) {
                text = ImageFiltered(
                  imageFilter: ImageFilter.blur(
                    sigmaX: d * 0.8,
                    sigmaY: d * 0.8,
                  ),
                  child: text,
                );
              }
              return Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: text,
                ),
              );
            },
          ),
        );
      },
    );
  }
}
