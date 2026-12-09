part of '../lyrics_view.dart';

/// Above lyrics written in romaji: offers the lyrics in the song's own
/// script, which can then show as written, romanized or both.
class _RomajiHint extends StatelessWidget {
  const _RomajiHint({required this.onFind, required this.onClose});

  final VoidCallback onFind, onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Glass(
      color: colors.onSurface.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(Radii.medium),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
        child: Row(
          children: [
            Icon(
              Icons.translate_rounded,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'These lyrics look like romaji.',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
            TextButton(onPressed: onFind, child: const Text('Find original')),
            IconButton(
              tooltip: "Don't show for this song",
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}
