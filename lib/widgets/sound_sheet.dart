import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/player_provider.dart';
import '../providers/sound_provider.dart';
import '../services/sound_effects.dart';
import 'dialogs.dart';

/// Speed, pitch, equalizer and bass boost. Everything applies to every
/// song and is remembered.
Future<void> showSoundSheet(BuildContext context) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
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

/// Speed and pitch, fade, and (on Android) the equalizer: the Sound sheet,
/// and Settings › Playback.
class SoundSettings extends ConsumerWidget {
  const SoundSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(soundEffectsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SpeedAndPitch(),
        const Divider(height: 32),
        const _Fade(),
        // The equalizer (and bass boost with it) exists on Android only.
        if (Platform.isAndroid) ...[
          const Divider(height: 32),
          switch (info) {
            AsyncData(value: final eq?) => _Equalizer(eq: eq),
            AsyncError(:final error) => Text(
              "Couldn't start the sound effects: $error",
            ),
            AsyncData() => const Text(
              'Play a song to change the equalizer and bass.',
            ),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ],
      ],
    );
  }
}

/// A section title with the current value and a Reset button.
class _Header extends StatelessWidget {
  const _Header(this.label, {this.value, this.onReset, this.trailing});

  final String label;
  final String? value;
  final VoidCallback? onReset;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(label, style: Theme.of(context).textTheme.titleMedium),
      ),
      if (value != null) Text(value!),
      if (trailing != null)
        trailing!
      else
        TextButton(onPressed: onReset, child: const Text('Reset')),
    ],
  );
}

/// Fade in and out between songs, 1-5 seconds. Remembered
/// (playback_memory_provider.dart).
class _Fade extends ConsumerWidget {
  const _Fade();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(audioHandlerProvider);
    final fade = ref.watch(fadeProvider).value ?? Duration.zero;
    final on = fade > Duration.zero;
    final seconds = fade.inSeconds.clamp(1, 5);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(
          'Fade between songs',
          value: on ? '$seconds s' : null,
          trailing: Switch(
            value: on,
            onChanged: (enabled) => handler.setFade(
              enabled ? const Duration(seconds: 2) : Duration.zero,
            ),
          ),
        ),
        if (on)
          Slider(
            value: seconds.toDouble(),
            min: 1,
            max: 5,
            divisions: 4,
            label: '$seconds s',
            onChanged: (value) =>
                handler.setFade(Duration(seconds: value.round())),
          ),
      ],
    );
  }
}

/// Speed and pitch sliders. They apply to every song and are remembered
/// (playback_memory_provider.dart).
class _SpeedAndPitch extends ConsumerWidget {
  const _SpeedAndPitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(audioHandlerProvider);
    final speed = ref.watch(speedProvider).value ?? 1;
    final pitch = (ref.watch(pitchProvider).value ?? 0).roundToDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(
          'Speed',
          value: '${speed.toStringAsFixed(2)}×',
          onReset: speed == 1 ? null : () => handler.setSpeed(1),
        ),
        Slider(
          value: speed.clamp(0.5, 2),
          min: 0.5,
          max: 2,
          divisions: 30,
          label: '${speed.toStringAsFixed(2)}×',
          onChanged: handler.setSpeed,
        ),
        _Header(
          'Pitch',
          value: pitch == 0
              ? 'Normal'
              : '${pitch > 0 ? '+' : ''}${pitch.round()}',
          onReset: pitch == 0 ? null : () => handler.setPitch(0),
        ),
        Slider(
          value: pitch.clamp(-6, 6),
          min: -6,
          max: 6,
          divisions: 12,
          label: '${pitch.round()}',
          onChanged: handler.setPitch,
        ),
      ],
    );
  }
}

/// Bass boost and the equalizer.
class _Equalizer extends ConsumerWidget {
  const _Equalizer({required this.eq});

  final EqualizerInfo eq;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sound = ref.watch(soundSettingsProvider);
    final notifier = ref.read(soundSettingsProvider.notifier);

    // Shows why a change failed instead of failing quietly.
    void run(Future<void> Function() change) =>
        change().catchError((Object error) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                "Couldn't change the sound: "
                '${error is PlatformException ? error.message : error}',
              ),
            ),
          );
        });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(
          'Bass boost',
          value: sound.bass == 0 ? 'Off' : '${sound.bass ~/ 10} %',
          onReset: sound.bass == 0
              ? null
              : () => run(() => notifier.setBass(0)),
        ),
        Slider(
          value: sound.bass.toDouble(),
          max: 1000,
          divisions: 20,
          onChanged: (v) => run(() => notifier.setBass(v.round())),
        ),
        const SizedBox(height: 16),
        _Header(
          'Equalizer',
          trailing: Switch(
            value: sound.equalizer,
            onChanged: (on) => run(() => notifier.setEqualizer(on)),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (i, name) in eq.presets.indexed)
              ChoiceChip(
                label: Text(name),
                selected: sound.preset == i,
                onSelected: sound.equalizer
                    ? (_) => run(() => notifier.usePreset(i))
                    : null,
              ),
          ],
        ),
        for (final (band, hz) in eq.frequencies.indexed)
          if (band < sound.bands.length)
            Row(
              children: [
                SizedBox(width: 64, child: Text(_frequency(hz))),
                Expanded(
                  child: Slider(
                    value: sound.bands[band]
                        .clamp(eq.minLevel, eq.maxLevel)
                        .toDouble(),
                    min: eq.minLevel.toDouble(),
                    max: eq.maxLevel.toDouble(),
                    onChanged: sound.equalizer
                        ? (v) => run(() => notifier.setBand(band, v.round()))
                        : null,
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    '${sound.bands[band] > 0 ? '+' : ''}'
                    '${(sound.bands[band] / 100).round()} dB',
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
      ],
    );
  }

  static String _frequency(int hz) => hz >= 1000
      ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz'
      : '$hz Hz';
}
