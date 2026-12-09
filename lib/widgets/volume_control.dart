import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import 'glass.dart';

import '../providers/player_provider.dart';
import '../services/audio_handler.dart';

/// How much one wheel notch or ↑/↓ press changes the volume.
const volumeStep = 0.05;

/// The level to go back to when unmuting, shared by every speaker button
/// and the M key.
double _beforeMute = 1;

/// Mutes, or brings back the level from before muting.
void toggleMute(OffBeatAudioHandler handler) {
  if (handler.volume == 0) {
    handler.setVolume(_beforeMute == 0 ? 1 : _beforeMute);
  } else {
    _beforeMute = handler.volume;
    handler.setVolume(0);
  }
}

/// OffBeat's own volume, as on a video site: the speaker mutes and unmutes,
/// the slider (or the mouse wheel over it) sets the level. Laptop only;
/// phones have volume keys.
class VolumeControl extends ConsumerStatefulWidget {
  const VolumeControl({super.key, this.popup = false});

  /// Only the speaker shows (Now Playing); the slider pops up above it
  /// while the mouse is over it, so the screen has one bar, the song's.
  final bool popup;

  @override
  ConsumerState<VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends ConsumerState<VolumeControl> {
  final _popup = OverlayPortalController();
  final _link = LayerLink();
  Timer? _hide;
  bool _dragging = false;

  void _show() {
    _hide?.cancel();
    if (!_popup.isShowing) _popup.show();
  }

  /// A moment's grace, so the mouse can travel from the speaker up to the
  /// slider.
  void _leave() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 250), () {
      if (!_dragging && mounted) _popup.hide();
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _set(double volume) =>
      ref.read(audioHandlerProvider).setVolume(volume.clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final volume = ref.watch(volumeProvider).value ?? 1;
    final muted = volume == 0;
    final slider = Tooltip(
      message: '${(volume * 100).round()}%',
      waitDuration: Duration.zero,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 3,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        ),
        child: Slider(
          value: volume,
          semanticFormatterCallback: (v) => '${(v * 100).round()}%',
          onChanged: _set,
        ),
      ),
    );
    void onWheel(PointerSignalEvent event) {
      if (event is PointerScrollEvent) {
        _set(volume + (event.scrollDelta.dy < 0 ? volumeStep : -volumeStep));
      }
    }

    final speaker = IconButton(
      tooltip: widget.popup ? null : (muted ? 'Unmute (M)' : 'Mute (M)'),
      icon: Icon(switch (volume) {
        0 => Icons.volume_off_rounded,
        < 0.5 => Icons.volume_down_rounded,
        _ => Icons.volume_up_rounded,
      }),
      onPressed: () => toggleMute(ref.read(audioHandlerProvider)),
    );

    if (!widget.popup) {
      return Listener(
        onPointerSignal: onWheel,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            speaker,
            SizedBox(width: 96, child: slider),
          ],
        ),
      );
    }

    return OverlayPortal(
      controller: _popup,
      overlayChildBuilder: (context) => CompositedTransformFollower(
        link: _link,
        targetAnchor: Alignment.topCenter,
        followerAnchor: Alignment.bottomCenter,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: MouseRegion(
            onEnter: (_) => _show(),
            onExit: (_) => _leave(),
            child: Listener(
              onPointerSignal: onWheel,
              child: Padding(
                // Overlaps the speaker a little: no gap to fall through.
                padding: const EdgeInsets.only(bottom: 4),
                child: Glass(
                  color: context.colors.glassRaised,
                  borderRadius: BorderRadius.circular(Radii.large),
                  outlined: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: SizedBox(
                      width: 44,
                      height: 150,
                      child: Column(
                        children: [
                          const SizedBox(height: 10),
                          Text(
                            '${(volume * 100).round()}%',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          Expanded(
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 14,
                                  ),
                                ),
                                child: Slider(
                                  value: volume,
                                  onChangeStart: (_) => _dragging = true,
                                  onChangeEnd: (_) {
                                    _dragging = false;
                                    _leave();
                                  },
                                  onChanged: _set,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _link,
        child: MouseRegion(
          onEnter: (_) => _show(),
          onExit: (_) => _leave(),
          child: Listener(onPointerSignal: onWheel, child: speaker),
        ),
      ),
    );
  }
}
