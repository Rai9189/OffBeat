import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../providers/karaoke_provider.dart';
import '../providers/player_provider.dart';
import '../providers/song_sound_provider.dart';
import '../providers/sound_provider.dart';
import '../services/sound_effects.dart';
import 'dialogs.dart';
import 'glass.dart';
import 'loading.dart';
import 'toast.dart';

/// Speed, pitch, equalizer and bass boost. Everything applies to every
/// song and is remembered.
Future<void> showSoundSheet(BuildContext context) => showGlassSheet(
  context: context,
  // On the laptop: two columns side by side, so all of it fits the
  // window without scrolling.
  maxWidth: 960,
  builder: (_) => const SafeArea(child: _SoundSheet()),
);

class _SoundSheet extends StatelessWidget {
  const _SoundSheet();

  @override
  Widget build(BuildContext context) => const SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The sheet is already inset by 16.
        SheetTitle('Sound', padding: EdgeInsets.only(bottom: 8)),
        SoundSettings(),
      ],
    ),
  );
}

/// Speed and pitch, fade, and the equalizer: the Sound sheet,
/// and Settings › Playback.
class SoundSettings extends ConsumerWidget {
  const SoundSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(soundEffectsProvider);
    final playback = [
      const _SpeedAndPitch(),
      const _Fade(),
      if (karaokeAvailable) ...[const Divider(height: 24), const _Karaoke()],
    ];
    // The equalizer and bass boost: Android's, or mpv's on Windows.
    final Widget? equalizer = Platform.isAndroid || Platform.isWindows
        ? switch (info) {
            AsyncData(value: final eq?) => _Equalizer(eq: eq),
            AsyncError(:final error) => Text(
              failureMessage(
                "Couldn't start the sound effects.",
                error,
                otherwise: 'Play a song, then open this again.',
              ),
            ),
            AsyncData() => const Text(
              'Play a song to change the equalizer and bass.',
            ),
            _ => const SizedBox(height: 48, child: DelayedSpinner()),
          }
        : null;
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 760 && equalizer != null) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: playback,
                ),
              ),
              const SizedBox(width: 32),
              Expanded(child: equalizer),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...playback,
            if (equalizer != null) ...[const Divider(height: 24), equalizer],
          ],
        );
      },
    );
  }
}

/// Karaoke on or off, and how much of the singer it leaves.
class _Karaoke extends ConsumerWidget {
  const _Karaoke();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final karaoke = ref.watch(karaokeProvider);
    final notifier = ref.read(karaokeProvider.notifier);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Karaoke', style: theme.textTheme.titleMedium),
            ),
            Switch(value: karaoke.on, onChanged: (_) => notifier.toggle()),
          ],
        ),
        if (karaoke.download case final done?)
          _Progress(
            'Downloading the karaoke model (67 MB), only this once',
            done,
          )
        else if (karaoke.busy)
          _Progress('Taking the vocals out of this song', karaoke.progress),
        _SliderRow(
          label: 'Vocals',
          value: '${(karaoke.vocals * 100).round()} %',
          slider: Slider(
            value: karaoke.vocals,
            max: 0.5,
            divisions: 2,
            label: '${(karaoke.vocals * 100).round()} %',
            onChanged: notifier.setVocals,
          ),
        ),
        Text(
          'An AI model hears the singer and takes them out, on this '
          'laptop. A song takes it about half a minute the first time; the '
          'next song is made while this one plays.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// A line of text with a progress bar under it; [value] null: no telling
/// how far yet.
class _Progress extends StatelessWidget {
  const _Progress(this.text, this.value);

  final String text;
  final double? value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value == null ? '$text…' : '$text… ${(value! * 100).round()} %',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: value),
      ],
    ),
  );
}

/// The space the karaoke music takes, and a button to free it.
/// One line: label, slider, value. A changed value is a button that puts
/// it back.
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.slider,
    this.onReset,
  });

  final String label;
  final String value;
  final Widget slider;

  /// Null while the value is the default.
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 72, child: Text(label)),
      Expanded(child: slider),
      SizedBox(
        width: 80,
        child: Align(
          alignment: Alignment.centerRight,
          child: onReset == null
              ? Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(value),
                )
              : TextButton.icon(
                  onPressed: onReset,
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: Text(value),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
        ),
      ),
    ],
  );
}

/// Speed and pitch sliders, and "Remember for this song", which keeps both
/// for the song playing (song_sound_provider.dart).
class _SpeedAndPitch extends ConsumerWidget {
  const _SpeedAndPitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final speed = ref.watch(speedProvider).value ?? 1;
    final pitch = (ref.watch(pitchProvider).value ?? 0).roundToDouble();
    final sound = ref.read(songSoundProvider.notifier);
    final remembered = ref.watch(songSoundProvider);
    final hasSong = ref.watch(currentSongProvider).value != null;

    return Column(
      children: [
        _SliderRow(
          label: 'Speed',
          value: '${speed.toStringAsFixed(2)}×',
          onReset: speed == 1 ? null : () => sound.setSpeed(1),
          slider: Slider(
            value: speed.clamp(0.5, 2),
            min: 0.5,
            max: 2,
            divisions: 30,
            label: '${speed.toStringAsFixed(2)}×',
            onChanged: sound.setSpeed,
          ),
        ),
        _SliderRow(
          label: 'Pitch',
          value: pitch == 0
              ? 'Normal'
              : '${pitch > 0 ? '+' : ''}${pitch.round()}',
          onReset: pitch == 0 ? null : () => sound.setPitch(0),
          slider: Slider(
            value: pitch.clamp(-6, 6),
            min: -6,
            max: 6,
            divisions: 12,
            label: '${pitch.round()}',
            onChanged: sound.setPitch,
          ),
        ),
        if (hasSong)
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Remember for this song'),
            subtitle: Text(
              remembered
                  ? 'This song always plays at this speed and pitch'
                  : 'Off: the speed is the same for every song, and the '
                        'pitch goes back to normal at the next song',
            ),
            value: remembered,
            onChanged: sound.setRemember,
          ),
      ],
    );
  }
}

/// Crossfade: the next song fades in over the end of this one, 1-10 s. Remembered
/// (playback_memory_provider.dart).
class _Fade extends ConsumerWidget {
  const _Fade();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(audioHandlerProvider);
    final fade = ref.watch(fadeProvider).value ?? Duration.zero;
    final on = fade > Duration.zero;
    final seconds = fade.inSeconds.clamp(1, 10);

    return Column(
      children: [
        Row(
          children: [
            const Expanded(child: Text('Crossfade')),
            Switch(
              value: on,
              onChanged: (enabled) => handler.setFade(
                enabled ? const Duration(seconds: 2) : Duration.zero,
              ),
            ),
          ],
        ),
        // Lined up with Speed and Pitch: a name, the slider, its value.
        if (on)
          _SliderRow(
            label: 'Length',
            value: '$seconds s',
            slider: Slider(
              value: seconds.toDouble(),
              min: 1,
              max: 10,
              divisions: 9,
              label: '$seconds s',
              onChanged: (value) =>
                  handler.setFade(Duration(seconds: value.round())),
            ),
          ),
      ],
    );
  }
}

/// The equalizer as mixer faders, its presets, and bass boost.
class _Equalizer extends ConsumerWidget {
  const _Equalizer({required this.eq});

  final EqualizerInfo eq;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sound = ref.watch(soundSettingsProvider);
    final notifier = ref.read(soundSettingsProvider.notifier);
    final changed = sound.bass != 0 || sound.bands.any((b) => b != 0);
    // The preset lit: the one chosen; Flat when nothing is changed; none
    // (Custom instead) after moving a band.
    final flat = eq.presets.indexOf('Flat');
    final lit =
        sound.preset ??
        (sound.bands.every((b) => b == 0) && flat >= 0 ? flat : null);

    // Shows why a change failed instead of failing quietly.
    void run(Future<void> Function() change) =>
        change().catchError((Object error) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            toast(failureMessage("Couldn't change the sound.", error)),
          );
        });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Equalizer',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Switch(
              value: sound.equalizer,
              onChanged: (on) => run(() => notifier.setEqualizer(on)),
            ),
          ],
        ),
        // Every preset in sight, wrapping onto more lines: a sideways row
        // hid the last ones, and a mouse can't scroll it at all.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, name) in eq.presets.indexed)
              ChoiceChip(
                label: Text(name),
                selected: lit == i,
                onSelected: sound.equalizer
                    ? (_) => run(() => notifier.usePreset(i))
                    : null,
              ),
            if (lit == null)
              ChoiceChip(
                label: const Text('Custom'),
                selected: true,
                onSelected: sound.equalizer ? (_) {} : null,
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final (band, hz) in eq.frequencies.indexed)
              if (band < sound.bands.length)
                Expanded(
                  child: _Fader(
                    level: sound.bands[band].clamp(eq.minLevel, eq.maxLevel),
                    min: eq.minLevel,
                    max: eq.maxLevel,
                    label: _frequency(hz),
                    onChanged: sound.equalizer
                        ? (v) => run(() => notifier.setBand(band, v))
                        : null,
                  ),
                ),
          ],
        ),
        const SizedBox(height: 8),
        _SliderRow(
          label: 'Bass',
          value: sound.bass == 0 ? 'Off' : '${sound.bass ~/ 10} %',
          slider: Slider(
            value: sound.bass.toDouble(),
            max: 1000,
            divisions: 20,
            onChanged: (v) => run(() => notifier.setBass(v.round())),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: changed ? () => run(notifier.reset) : null,
            child: const Text('Reset all'),
          ),
        ),
      ],
    );
  }

  static String _frequency(int hz) => hz >= 1000
      ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}k'
      : '$hz';
}

/// A vertical mixer fader for one band, in millibels. Drag or tap to set.
/// It claims vertical drags first, so moving it doesn't scroll the sheet.
class _Fader extends StatelessWidget {
  const _Fader({
    required this.level,
    required this.min,
    required this.max,
    required this.label,
    required this.onChanged,
  });

  final int level, min, max;
  final String label;
  final ValueChanged<int>? onChanged;

  static const _height = 160.0;
  static const _knobWidth = 28.0, _knobHeight = 14.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onChanged != null;
    final db = (level / 100).round();
    // 0 at the bottom, 1 at the top.
    final t = (level - min) / (max - min);
    final zero = (0 - min) / (max - min);
    const travel = _height - _knobHeight;

    void setFrom(double dy) {
      final at = 1 - ((dy - _knobHeight / 2) / travel).clamp(0.0, 1.0);
      // Whole dB steps: half-dB jitter isn't audible and spams the effect.
      final next = ((min + at * (max - min)) / 100).round() * 100;
      if (next != level) onChanged!(next.clamp(min, max));
    }

    return Semantics(
      label: '$label Hz',
      value: '$db dB',
      slider: true,
      child: Column(
        children: [
          Text(
            '${db > 0 ? '+' : ''}$db',
            style: TextStyle(
              fontFeatures: const [FontFeature.tabularFigures()],
              color: enabled ? null : colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (d) => setFrom(d.localPosition.dy) : null,
            onVerticalDragUpdate: enabled
                ? (d) => setFrom(d.localPosition.dy)
                : null,
            child: SizedBox(
              height: _height,
              width: 48,
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  // Track, with a tick at 0 dB.
                  Positioned(
                    top: _knobHeight / 2,
                    bottom: _knobHeight / 2,
                    child: Container(
                      width: 4,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Positioned(
                    top: _knobHeight / 2 + (1 - zero) * travel - 1,
                    child: Container(
                      width: 16,
                      height: 2,
                      color: colors.outline,
                    ),
                  ),
                  Positioned(
                    top: (1 - t) * travel,
                    child: Container(
                      width: _knobWidth,
                      height: _knobHeight,
                      decoration: BoxDecoration(
                        color: enabled ? colors.primary : colors.outline,
                        borderRadius: BorderRadius.circular(Radii.small / 2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }
}
