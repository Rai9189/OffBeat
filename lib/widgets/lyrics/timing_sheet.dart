part of '../lyrics_view.dart';

/// `1:02.30`: a lyric time to the hundredth, as it is nudged.
String _timeLabel(Duration time) {
  final hundredths = (time.inMilliseconds % 1000 ~/ 10).toString().padLeft(
    2,
    '0',
  );
  final seconds = (time.inSeconds % 60).toString().padLeft(2, '0');
  return '${time.inMinutes}:$seconds.$hundredths';
}

/// Sets when one line starts, or where a break goes: nudged by a tenth or
/// half a second, or set to where the song is now. Play from here plays
/// from just before it, to hear whether it fits.
class _TimingSheet extends ConsumerStatefulWidget {
  const _TimingSheet({
    required this.title,
    required this.line,
    required this.initial,
    required this.onSave,
    this.earliest = Duration.zero,
    this.latest,
    this.offerAfter = false,
  });

  final String title;

  /// The words of the line (empty for a break), to see which it is.
  final String line;
  final Duration initial;

  /// The time can't go outside these: a break stays between its lines.
  final Duration earliest;
  final Duration? latest;

  /// Offers to move the lines after it too.
  final bool offerAfter;

  /// Called with the chosen time and whether later lines move with it.
  final void Function(Duration time, bool after) onSave;

  @override
  ConsumerState<_TimingSheet> createState() => _TimingSheetState();
}

class _TimingSheetState extends ConsumerState<_TimingSheet> {
  late Duration _time = widget.initial;
  bool _after = false;

  void _set(Duration time) {
    var t = time < widget.earliest ? widget.earliest : time;
    if (widget.latest case final latest? when t > latest) t = latest;
    setState(() => _time = t);
  }

  void _playFromHere() {
    final handler = ref.read(audioHandlerProvider);
    final from = _time - const Duration(seconds: 2);
    handler.seek(from < Duration.zero ? Duration.zero : from);
    handler.play();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(positionProvider).value ?? Duration.zero;
    final colors = context.colors;
    Widget nudge(int millis) => OutlinedButton(
      onPressed: () => _set(_time + Duration(milliseconds: millis)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(52, 40),
      ),
      child: Text(
        '${millis < 0 ? '−' : '+'}${(millis.abs() / 1000).toString()}',
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            widget.line.isEmpty ? 'Instrumental break' : widget.line,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              nudge(-500),
              nudge(-100),
              Expanded(
                child: Text(
                  _timeLabel(_time),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              nudge(100),
              nudge(500),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: _playFromHere,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Play from here'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _set(now),
                icon: const Icon(Icons.my_location_rounded),
                // Figures of one width: the label doesn't jitter as it counts.
                label: Text(
                  'Set to now (${_timeLabel(now)})',
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          if (widget.offerAfter)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _after,
              onChanged: (value) => setState(() => _after = value ?? false),
              title: const Text('Move the lines after it too'),
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onSave(_time, _after);
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
