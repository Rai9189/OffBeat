part of '../edit_song_screen.dart';

/// Why the song couldn't be opened, in words for people: no permission
/// (with a button that asks for it) or an unreadable file. The technical
/// error stays behind "Show details".
class _LoadError extends StatefulWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;

  /// Loads again, which asks for the permission first.
  final VoidCallback onRetry;

  @override
  State<_LoadError> createState() => _LoadErrorState();
}

class _LoadErrorState extends State<_LoadError> {
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    if (widget.error is WriteAccessDenied) {
      return EmptyState(
        icon: Icons.lock_outline_rounded,
        title: "OffBeat can't change files yet",
        hint: 'Allow "All files access" so tags and covers can be saved.',
        action: FilledButton(
          onPressed: widget.onRetry,
          child: const Text('Allow access'),
        ),
      );
    }
    return EmptyState(
      icon: Icons.error_outline_rounded,
      title: "Couldn't read this file",
      hint: 'It may have been moved, deleted, or be damaged.',
      action: Column(
        children: [
          FilledButton.tonal(
            onPressed: widget.onRetry,
            child: const Text('Try again'),
          ),
          TextButton(
            onPressed: () => setState(() => _details = !_details),
            child: Text(_details ? 'Hide details' : 'Show details'),
          ),
          if (_details)
            SelectableText(
              '${widget.error}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.colors.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
