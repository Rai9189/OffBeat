import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../models/song.dart';
import '../services/share_image.dart';
import 'cover_art.dart';
import 'glass.dart';
import 'toast.dart';

/// A sheet to share lyrics as a picture: a card with the cover, the song
/// and the lines picked from [lines] starting at [start], on the blurred
/// cover or a flat color.
Future<void> showLyricShareSheet(
  BuildContext context, {
  required Song song,
  required List<String> lines,
  required int start,
}) => showGlassSheet<void>(
  context: context,
  builder: (_) => _LyricShareSheet(song: song, lines: lines, start: start),
);

/// The card's backgrounds, in the order they are offered.
enum _CardLook { blur, coverColor, ink, white, accent }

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

  /// The cover's main color, once it's read.
  Color? _coverColor;

  /// The blurred cover when there is one, else ink.
  late _CardLook _look = widget.song.coverPath == null
      ? _CardLook.ink
      : _CardLook.blur;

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

  /// Kept by kind, so the pick stays put when the cover color turns up.
  List<_CardLook> get _looks => [
    if (widget.song.coverPath != null) _CardLook.blur,
    if (_coverColor != null) _CardLook.coverColor,
    _CardLook.ink,
    _CardLook.white,
    _CardLook.accent,
  ];

  /// The flat color of [look]; null for the blurred cover.
  Color? _colorOf(_CardLook look) => switch (look) {
    _CardLook.blur => null,
    _CardLook.coverColor => _coverColor,
    _CardLook.ink => OffBeatColors.ink,
    _CardLook.white => Colors.white,
    _CardLook.accent => OffBeatColors.accent,
  };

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
    final looks = _looks;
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
                child: _Card(
                  shotKey: _card,
                  song: widget.song,
                  lines: _picked,
                  background: _colorOf(_look),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final look in looks)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Semantics(
                      button: true,
                      selected: look == _look,
                      label: switch (look) {
                        _CardLook.blur => 'Blurred cover',
                        _CardLook.coverColor => 'Cover color',
                        _CardLook.ink => 'Black',
                        _CardLook.white => 'White',
                        _CardLook.accent => 'Green',
                      },
                      child: GestureDetector(
                        onTap: () => setState(() => _look = look),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: _colorOf(look),
                            // The blurred cover shows as the cover itself.
                            image: look == _CardLook.blur
                                ? DecorationImage(
                                    image: coverImage(
                                      widget.song.coverPath!,
                                      width: 64,
                                    ),
                                    fit: BoxFit.cover,
                                  )
                                : null,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: look == _look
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
/// the OffBeat mark at the bottom. On a flat color with ivory or ink text,
/// or with [background] null on the cover blurred under a dark veil.
class _Card extends StatelessWidget {
  const _Card({
    required this.shotKey,
    required this.song,
    required this.lines,
    required this.background,
  });

  /// What the shared picture is taken of: inside the rounded corners, so
  /// the picture's corners are the card's, not see-through (galleries and
  /// chat apps turn those white).
  final GlobalKey shotKey;
  final Song song;
  final List<String> lines;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final background = this.background;
    final cover = song.coverPath;
    final light = background != null && background.computeLuminance() > 0.4;
    final text = light ? OffBeatColors.ink : OffBeatColors.textPrimary;
    final quiet = text.withValues(alpha: 0.7);

    return MediaQuery.withNoTextScaling(
      child: AspectRatio(
        aspectRatio: 4 / 5,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.large),
          child: RepaintBoundary(
            key: shotKey,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                if (background != null)
                  Positioned.fill(child: ColoredBox(color: background))
                else if (cover != null) ...[
                  // Tiny and stretched smooth: as soft as a blur, as the Now
                  // Playing backdrop does it.
                  Positioned.fill(
                    child: Image(
                      image: coverImage(cover, width: 10),
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                  Positioned.fill(
                    child: ColoredBox(
                      color: OffBeatColors.ink.withValues(alpha: 0.5),
                    ),
                  ),
                ],
                Padding(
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
                          SvgPicture.asset(
                            'assets/logo/offbeat.svg',
                            width: 18,
                          ),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
