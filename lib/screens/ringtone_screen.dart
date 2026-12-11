import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/theme.dart';
import '../core/utils/format_duration.dart';
import '../core/utils/friendly_error.dart';
import '../models/song.dart';
import '../providers/player_provider.dart';
import '../services/ringtone.dart';
import '../widgets/cover_art.dart';
import '../widgets/toast.dart';

/// Picks a part of [song] and saves it as a ringtone, notification or alarm
/// sound. Android only.
class RingtoneScreen extends ConsumerStatefulWidget {
  const RingtoneScreen({super.key, required this.song});

  static Route<void> route(Song song) =>
      MaterialPageRoute(builder: (_) => RingtoneScreen(song: song));

  final Song song;

  @override
  ConsumerState<RingtoneScreen> createState() => _RingtoneScreenState();
}

class _RingtoneScreenState extends ConsumerState<RingtoneScreen> {
  static const _nudge = Duration(milliseconds: 100);

  late final _length = widget.song.duration ?? Duration.zero;
  var _start = Duration.zero;
  late var _end = _length < const Duration(seconds: 30)
      ? _length
      : const Duration(seconds: 30);
  var _type = RingtoneType.ringtone;
  var _fade = true;
  var _busy = false;

  void _setPart(Duration start, Duration end) {
    if (end - start < _nudge) return;
    ref.read(clipPreviewProvider.notifier).stop();
    setState(() {
      _start = start;
      _end = end;
    });
  }

  Future<void> _save({required bool setDefault}) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    ref.read(clipPreviewProvider.notifier).stop();
    setState(() => _busy = true);
    try {
      final folder = await saveRingtone(
        songPath: widget.song.path,
        start: _start,
        end: _end,
        fade: _fade,
        title: '${widget.song.title} (${_type.label.toLowerCase()})',
        type: _type,
        setDefault: setDefault,
      );
      messenger.showSnackBar(
        toast(
          setDefault
              ? 'Set as your ${_type.label.toLowerCase()} sound'
              : 'Saved in ${p.basename(folder)}',
        ),
      );
      navigator.pop();
    } on PlatformException catch (e) {
      messenger.showSnackBar(
        toast(
          e.code == 'denied'
              ? 'Allow "Modify system settings" to change the sound'
              : failureMessage("Couldn't save the sound.", e),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final playing = ref.watch(clipPreviewProvider);
    final preview = ref.read(clipPreviewProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Ringtone')),
      // Always in reach, also on small screens or with large text.
      bottomNavigationBar: _length == Duration.zero
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _save(setDefault: false),
                        child: const Text('Save only'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _busy ? null : () => _save(setDefault: true),
                        child: _busy
                            ? SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: context.colors.onPrimary,
                                ),
                              )
                            // Says what will change, not just "Set".
                            : Text(
                                'Set as ${_type.label.toLowerCase()} sound',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      body: _length == Duration.zero
          ? const Center(child: Text("This song's length is unknown"))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                Row(
                  children: [
                    CoverArt(
                      coverPath: song.coverPath,
                      title: song.title,
                      artist: song.artist,
                      size: 56,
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
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // What it's for first: it decides the button below.
                SegmentedButton<RingtoneType>(
                  showSelectedIcon: false,
                  segments: [
                    for (final type in RingtoneType.values)
                      ButtonSegment(value: type, label: Text(type.label)),
                  ],
                  selected: {_type},
                  onSelectionChanged: _busy
                      ? null
                      : (selection) => setState(() => _type = selection.single),
                ),
                const SizedBox(height: 16),
                // The cutter: start, play, end on one line, the range under it.
                Card(
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Radii.medium),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: _Nudger(
                                  label: 'Start',
                                  value: _start,
                                  onLess: _start > Duration.zero
                                      ? () => _setPart(_start - _nudge, _end)
                                      : null,
                                  onMore: () => _setPart(_start + _nudge, _end),
                                ),
                              ),
                            ),
                            IconButton.filled(
                              tooltip: playing ? 'Stop' : 'Preview',
                              iconSize: 32,
                              style: IconButton.styleFrom(
                                fixedSize: const Size.square(64),
                              ),
                              icon: Icon(
                                playing
                                    ? Icons.stop_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                              onPressed: _busy
                                  ? null
                                  : playing
                                  ? preview.stop
                                  : () => preview.play(
                                      song.path,
                                      _start,
                                      _end,
                                      fade: _fade,
                                    ),
                            ),
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: _Nudger(
                                  label: 'End',
                                  value: _end,
                                  onLess: () => _setPart(_start, _end - _nudge),
                                  onMore: _end < _length
                                      ? () => _setPart(_start, _end + _nudge)
                                      : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        RangeSlider(
                          max: _length.inMilliseconds.toDouble(),
                          values: RangeValues(
                            _start.inMilliseconds.toDouble(),
                            _end.inMilliseconds.toDouble(),
                          ),
                          onChanged: _busy
                              ? null
                              : (values) => _setPart(
                                  Duration(milliseconds: values.start.round()),
                                  Duration(milliseconds: values.end.round()),
                                ),
                        ),
                        Text(
                          '${_time(_end - _start)} of ${formatDuration(_length)}',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: context.colors.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                        const Divider(height: 24),
                        SwitchListTile(
                          title: const Text('Fade in & out'),
                          subtitle: const Text(
                            'One second at the start and end',
                          ),
                          value: _fade,
                          onChanged: _busy
                              ? null
                              : (on) {
                                  preview.stop();
                                  setState(() => _fade = on);
                                },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// `1:23.4`: minutes, seconds and tenths.
String _time(Duration d) =>
    '${formatDuration(d)}.${(d.inMilliseconds % 1000) ~/ 100}';

/// A time with buttons that move it 0.1 seconds back or forward.
class _Nudger extends StatelessWidget {
  const _Nudger({
    required this.label,
    required this.value,
    required this.onLess,
    required this.onMore,
  });

  final String label;
  final Duration value;
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: TextStyle(color: context.colors.onSurfaceVariant)),
        Row(
          children: [
            IconButton(
              tooltip: '$label 0.1 s earlier',
              icon: const Icon(Icons.remove_rounded),
              onPressed: onLess,
            ),
            Text(
              _time(value),
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            IconButton(
              tooltip: '$label 0.1 s later',
              icon: const Icon(Icons.add_rounded),
              onPressed: onMore,
            ),
          ],
        ),
      ],
    );
  }
}
