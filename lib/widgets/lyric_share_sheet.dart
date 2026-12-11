import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../models/song.dart';
import '../services/share_image.dart';
import 'cover_art.dart';
import 'glass.dart';
import 'toast.dart';

/// A sheet to share lyrics as a picture: a card in a flat color with the
/// cover, the song and the lines picked from [lines] starting at [start].
Future<void> showLyricShareSheet(
  BuildContext context, {
  required Song song,
  required List<String> lines,
  required int start,
}) => showGlassSheet<void>(
  context: context,
  builder: (_) => _LyricShareSheet(song: song, lines: lines, start: start),
);

class _LyricShareSheet extends StatefulWidget {
  const _LyricShareSheet({
    required this.song,
    required this.lines,
    required this.start,
  });

  final Song song;
  final List<String> lines;
  final int start;

  @override
  State<_LyricShareSheet> createState() => _LyricShareSheetState();
}

class _LyricShareSheetState extends State<_LyricShareSheet> {
  final _card = GlobalKey();
  int _count = 2;
  bool _sharing = false;

  /// The card's color: from the cover once it's read, or a palette one.
  Color? _coverColor;
  int _swatch = 0;

  @override
  void initState() {
    super.initState();
    _readCoverColor();
  }

  Future<void> _readCoverColor() async {
    final cover = widget.song.coverPath;
    if (cover == null) return;
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: coverImage(cover, width: 64),
        brightness: Brightness.dark,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      );
      if (mounted) setState(() => _coverColor = scheme.primaryContainer);
    } catch (_) {
      // Keeps the palette colors.
    }
  }

  /// Non-empty lines from [start], at most [_count].
  List<String> get _picked => [
    for (final line in widget.lines.skip(widget.start))
      if (line.trim().isNotEmpty) line,
  ].take(_count).toList();

  List<Color> get _swatches => [
    ?_coverColor,
    OffBeatColors.ink,
    OffBeatColors.accent,
  ];

  Future<void> _share() async {
    setState(() => _sharing = true);
    try {
      await shareBoundaryImage(
        _card,
        fileName: 'offbeat-lyrics.png',
        text: '${widget.song.title} · ${widget.song.artist}',
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _sharing = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(toast(failureMessage("Couldn't share.", error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final swatches = _swatches;
    final background = swatches[_swatch.clamp(0, swatches.length - 1)];
    final available = [
      for (final line in widget.lines.skip(widget.start))
        if (line.trim().isNotEmpty) line,
    ].length;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: RepaintBoundary(
                  key: _card,
                  child: _Card(
                    song: widget.song,
                    lines: _picked,
                    background: background,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final (i, color) in swatches.indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Semantics(
                      button: true,
                      selected: i == _swatch,
                      label: 'Card color ${i + 1}',
                      child: GestureDetector(
                        onTap: () => setState(() => _swatch = i),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: i == _swatch
                                  ? colors.onSurface
                                  : colors.onSurface.withValues(alpha: 0.2),
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: 'Fewer lines',
                  icon: const Icon(Icons.remove_rounded),
                  onPressed: _count > 1 ? () => setState(() => _count--) : null,
                ),
                Text('$_count ${_count == 1 ? 'line' : 'lines'}'),
                IconButton(
                  tooltip: 'More lines',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: _count < 4 && _count < available
                      ? () => setState(() => _count++)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _sharing ? null : _share,
              icon: const Icon(Icons.ios_share_rounded),
              label: const Text('Share'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture itself, 4:5 like a post: song at the top, the lines big,
/// the OffBeat mark at the bottom. Flat color, ivory or ink text.
class _Card extends StatelessWidget {
  const _Card({
    required this.song,
    required this.lines,
    required this.background,
  });

  final Song song;
  final List<String> lines;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final light = background.computeLuminance() > 0.4;
    final text = light ? OffBeatColors.ink : OffBeatColors.textPrimary;
    final quiet = text.withValues(alpha: 0.7);

    return MediaQuery.withNoTextScaling(
      child: AspectRatio(
        aspectRatio: 4 / 5,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(Radii.large),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CoverArt(
                      coverPath: song.coverPath,
                      title: song.title,
                      artist: song.artist,
                      size: 44,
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
                            style: TextStyle(
                              color: text,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: quiet, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: 272,
                        child: Text(
                          lines.join('\n'),
                          style: TextStyle(
                            color: text,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    SvgPicture.asset('assets/logo/offbeat.svg', width: 18),
                    const SizedBox(width: 6),
                    Text(
                      'OffBeat',
                      style: TextStyle(
                        color: quiet,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
