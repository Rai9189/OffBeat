import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import '../providers/player_provider.dart';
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
  static const _lineHeight = 44.0;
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
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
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

    return ListView.builder(
      controller: _scroll,
      itemExtent: _lineHeight,
      itemCount: _lines.length,
      itemBuilder: (context, index) {
        final line = _lines[index];
        final isCurrent = index == current;
        return InkWell(
          borderRadius: BorderRadius.circular(Radii.small),
          onTap: () => ref.read(audioHandlerProvider).seek(line.time),
          child: Center(
            child: Text(
              line.text.isEmpty ? '♪' : line.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium?.copyWith(
                color: isCurrent
                    ? context.colors.primary
                    : context.colors.onSurfaceVariant,
                fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        );
      },
    );
  }
}
