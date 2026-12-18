import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../models/song.dart';
import '../services/sort_lines.dart';
import '../widgets/song_page.dart';

/// Lyrics pasted with romaji and a translation mixed in, as lyric sites
/// lay them out (line by line, or verse by verse in blocks): every line
/// numbered with a guess at what it is, changed with a tap. Use keeps the
/// lyrics with their translation, and the romaji as each line's own.
class SortLinesScreen extends StatefulWidget {
  const SortLinesScreen({super.key, required this.text, this.song});

  final String text;
  final Song? song;

  static Route<SortedLines> route(String text, {Song? song}) =>
      MaterialPageRoute(
        builder: (_) => SortLinesScreen(text: text, song: song),
      );

  @override
  State<SortLinesScreen> createState() => _SortLinesScreenState();
}

class _SortLinesScreenState extends State<SortLinesScreen> {
  late final List<PastedLine> _lines = pastedLines(widget.text);
  late final List<LineRole> _roles = guessRoles(_lines);
  bool _preview = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final sorted = sortLines(_lines, _roles);
    final check = sorted.check.toSet();
    int count(LineRole role) => _roles.where((r) => r == role).length;
    final counts = [
      for (final role in [
        LineRole.lyrics,
        LineRole.romaji,
        LineRole.translation,
      ])
        '${count(role)} ${role.label.toLowerCase()}',
    ].join(' · ');

    final lines = ListView.builder(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: _lines.length,
      itemBuilder: (context, i) {
        final role = _roles[i];
        // A new verse starts: a little room above it.
        final newVerse = i > 0 && _lines[i].verse != _lines[i - 1].verse;
        return Padding(
          padding: EdgeInsets.only(top: newVerse ? 12 : 0),
          child: ListTile(
            dense: true,
            leading: SizedBox(
              width: 48,
              child: Row(
                children: [
                  Text(
                    '${i + 1}',
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (check.contains(i + 1))
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 14,
                      color: colors.error,
                    ),
                ],
              ),
            ),
            title: Text(
              _lines[i].text,
              style: TextStyle(
                color: role == LineRole.skip ? colors.onSurfaceVariant : null,
                decoration: role == LineRole.skip
                    ? TextDecoration.lineThrough
                    : null,
              ),
            ),
            trailing: _RoleChip(
              role: role,
              onTap: () => setState(() => _roles[i] = role.next),
            ),
            onTap: () => setState(() => _roles[i] = role.next),
          ),
        );
      },
    );

    final preview = ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      itemCount: sorted.preview.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final (:line, :romaji, :translation) = sorted.preview[i];
        final faint = TextStyle(color: colors.onSurfaceVariant);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(line, style: textTheme.titleMedium),
            if (romaji != null) Text(romaji, style: faint),
            if (translation != null)
              Text(
                translation,
                style: faint.copyWith(fontStyle: FontStyle.italic),
              ),
          ],
        );
      },
    );

    return SongPage(
      title: 'Sort lines',
      song: widget.song,
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilledButton(
            onPressed: sorted.preview.isEmpty
                ? null
                : () => Navigator.of(context).pop(sorted),
            child: const Text('Use'),
          ),
        ),
      ],
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  'Tap a line to change what it is. Romaji and translation '
                  'go with the lyrics above them.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    Expanded(child: Text(counts, style: textTheme.labelLarge)),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: false, label: Text('Lines')),
                        ButtonSegment(value: true, label: Text('Preview')),
                      ],
                      selected: {_preview},
                      onSelectionChanged: (s) =>
                          setState(() => _preview = s.first),
                    ),
                  ],
                ),
              ),
              // Always there, one line high: a warning coming or going
              // doesn't move the lines under a finger about to tap.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Icon(
                      check.isEmpty
                          ? Icons.check_rounded
                          : Icons.warning_amber_rounded,
                      size: 18,
                      color: check.isEmpty
                          ? colors.onSurfaceVariant
                          : colors.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        check.isEmpty
                            ? 'Every line lines up'
                            : "Check line${check.length == 1 ? '' : 's'} "
                                  '${check.join(', ')}: not as many lines as '
                                  'the lyrics above them.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: check.isEmpty ? colors.onSurfaceVariant : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: !_preview
                    ? lines
                    : sorted.preview.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'No line is marked as Lyrics yet. Go back to '
                            'Lines and tap a label until it says Lyrics.',
                            textAlign: TextAlign.center,
                            style: textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    : preview,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a line is, as a small label; a tap moves it on to the next.
class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.role, required this.onTap});

  final LineRole role;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Told apart by shape as well as color: the theme has one accent.
    final (background, foreground, edge) = switch (role) {
      LineRole.lyrics => (colors.primary, colors.onPrimary, null),
      LineRole.romaji => (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
        null,
      ),
      LineRole.translation => (
        Colors.transparent,
        colors.primary,
        colors.primary,
      ),
      LineRole.skip => (
        Colors.transparent,
        colors.onSurfaceVariant,
        colors.outlineVariant,
      ),
    };
    return Tooltip(
      message: 'Tap to change',
      child: Material(
        color: background,
        shape: StadiumBorder(
          side: edge == null ? BorderSide.none : BorderSide(color: edge),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          // Grows with large text instead of cutting the label off.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 92, minHeight: 28),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Center(
                widthFactor: 1,
                child: Text(
                  role.label,
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: foreground),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
