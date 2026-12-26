import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../providers/karaoke_provider.dart';
import '../providers/natural_vocals_provider.dart';
import '../providers/player_provider.dart';
import '../providers/song_sound_provider.dart';
import '../providers/sound_provider.dart';
import '../services/sound_effects.dart';
import 'dialogs.dart';
import 'glass.dart';
import 'loading.dart';
import 'toast.dart';

/// Speed, pitch, natural vocals, karaoke, equalizer and bass boost. The pin
/// in the title keeps speed, pitch and voice for the song playing.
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
        SheetTitle(
          'Sound',
          padding: EdgeInsets.only(bottom: 8),
          trailing: _RememberPin(),
        ),
        SoundSettings(),
      ],
    ),
  );
}

/// "Remember for this song" as a pin by the title: keeps the speed, pitch,
/// voice colour and natural vocals for the song playing
/// (song_sound_provider.dart).
class _RememberPin extends ConsumerWidget {
  const _RememberPin();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(currentSongProvider).value == null) {
      return const SizedBox.shrink();
    }
    final remembered = ref.watch(songSoundProvider);
    return Tooltip(
      message: remembered
          ? 'This song always plays at this speed, pitch and voice'
          : 'Off: the speed is the same for every song, and the pitch and '
                'voice go back to normal at the next song',
      child: FilterChip(
        avatar: Icon(
          remembered ? Icons.push_pin_rounded : Icons.push_pin_outlined,
          size: 18,
        ),
        showCheckmark: false,
        label: Text(remembered ? 'Remembered' : 'Remember'),
        selected: remembered,
        onSelected: ref.read(songSoundProvider.notifier).setRemember,
      ),
    );
  }
}

/// Speed and pitch, natural vocals, karaoke and the equalizer: the Sound
/// sheet, and Settings › Playback.
class SoundSettings extends ConsumerWidget {
  const SoundSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(soundEffectsProvider);
    final playback = [
      const _SpeedAndPitch(),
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
            Text('Karaoke', style: theme.textTheme.titleMedium),
            _Info(
              Platform.isAndroid
                  ? 'Your laptop takes the singer out and sends the song '
                        'here: about a minute the first time. After that it '
                        'is on the phone, laptop or not, and Voice colour '
                        'changes only the singer.'
                  : 'An AI model hears the singer and takes them out, on this '
                        'device. A song takes it about half a minute the '
                        'first time; the next song is made while this one '
                        'plays.',
            ),
            const Spacer(),
            Switch(value: karaoke.on, onChanged: (_) => notifier.toggle()),
          ],
        ),
        if (karaoke.download case final done?)
          _Progress(
            'Downloading the karaoke model (67 MB), only this once',
            done,
          )
        else if (karaoke.busy)
          _Progress(
            karaoke.copying
                ? 'Copying to this phone'
                : Platform.isAndroid && karaoke.progress != null
                ? 'Your laptop is taking the vocals out'
                : Platform.isAndroid
                ? 'Getting this song ready'
                : 'Taking the vocals out of this song',
            karaoke.copying ? null : karaoke.progress,
          )
        else if (karaoke.missing case final why?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(why, style: theme.textTheme.bodySmall)),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: notifier.retry,
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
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
      ],
    );
  }
}

/// An ⓘ that tells more on a tap (phone) or a hover (laptop).
class _Info extends StatelessWidget {
  const _Info(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: message,
    triggerMode: TooltipTriggerMode.tap,
    showDuration: const Duration(seconds: 6),
    child: Padding(
      // On a phone 48 by 48, as a finger needs; the icon stays by its name.
      padding: Platform.isAndroid
          ? const EdgeInsets.fromLTRB(8, 15, 22, 15)
          : const EdgeInsets.all(8),
      child: Icon(
        Icons.info_outline_rounded,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// Natural vocals on or off, and how far the current song's version is.
class _NaturalVocals extends ConsumerWidget {
  const _NaturalVocals();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vocals = ref.watch(naturalVocalsProvider);
    final notifier = ref.read(naturalVocalsProvider.notifier);
    final sound = ref.read(songSoundProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            FilterChip(
              label: const Text('Natural vocals'),
              selected: vocals.on,
              onSelected: sound.setNatural,
            ),
            const _Info(
              'The singer keeps their own voice when the pitch moves. '
              'Off: the whole song moves, voice and all. With the pin on, '
              'this song keeps its own choice.',
            ),
          ],
        ),
        if (vocals.busy || vocals.improving)
          Row(
            children: [
              Expanded(
                child: _Progress(
                  vocals.improving
                      ? 'Improving: finding the singer'
                      : 'Preparing natural vocals',
                  vocals.progress,
                ),
              ),
              IconButton(
                tooltip: 'Stop preparing',
                onPressed: notifier.cancel,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
        const VoiceColour(),
      ],
    );
  }
}

/// The voice's colour (formant), folded away as it's seldom wanted. A new
/// one takes work, so the song only changes once the slider is let go.
@visibleForTesting
class VoiceColour extends ConsumerStatefulWidget {
  const VoiceColour({super.key});

  @override
  ConsumerState<VoiceColour> createState() => _VoiceColourState();
}

class _VoiceColourState extends ConsumerState<VoiceColour> {
  /// Where the slider is while it is dragged.
  double? _dragged;

  Future<void> _set(double value) async {
    await ref.read(songSoundProvider.notifier).setFormant(value);
    // Not when it is being dragged again already.
    if (mounted && _dragged == value) setState(() => _dragged = null);
  }

  @override
  Widget build(BuildContext context) {
    final set = ref.watch(formantProvider).value ?? 0;
    final formant = (_dragged ?? set).roundToDouble();
    final sound = ref.read(songSoundProvider.notifier);
    final theme = Theme.of(context);

    return Theme(
      // No lines above and below the fold.
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        dense: true,
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        initiallyExpanded: formant != 0,
        onExpansionChanged: (open) {
          if (open) ref.read(naturalVocalsProvider.notifier).prepare();
        },
        title: const Text('Voice colour'),
        subtitle: formant == 0
            ? null
            : Text(
                '${formant > 0 ? '+' : ''}${formant.round()}, '
                '${formant > 0 ? 'thinner' : 'heavier'}',
              ),
        children: [
          _SliderRow(
            label: 'Voice',
            value: formant == 0
                ? 'Normal'
                : '${formant > 0 ? '+' : ''}${formant.round()}',
            onReset: formant == 0 ? null : () => sound.setFormant(0),
            slider: Slider(
              value: formant.clamp(-6, 6),
              min: -6,
              max: 6,
              divisions: 12,
              label: '${formant.round()}',
              onChangeStart: (_) =>
                  ref.read(naturalVocalsProvider.notifier).prepare(),
              onChanged: (v) => setState(() => _dragged = v),
              onChangeEnd: _set,
            ),
          ),
          Text(
            'Up sounds thinner, down heavier; the notes stay where they '
            'are. Heard a moment after you let go.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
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
          value == null ? '$text…' : '$text… ${(value! * 100).floor()} %',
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

/// Speed and pitch sliders, and natural vocals.
class _SpeedAndPitch extends ConsumerWidget {
  const _SpeedAndPitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final speed = ref.watch(speedProvider).value ?? 1;
    final pitch = (ref.watch(pitchProvider).value ?? 0).roundToDouble();
    final sound = ref.read(songSoundProvider.notifier);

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
        if (naturalVocalsAvailable) const _NaturalVocals(),
      ],
    );
  }
}

/// Crossfade: the next song fades in over the end of this one, 1-10 s.
/// Remembered (playback_memory_provider.dart). In Settings › Playback: set
/// once, not while listening.
class CrossfadeSettings extends ConsumerWidget {
  const CrossfadeSettings({super.key});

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
            // One line for the presets: chips took three. Custom shows
            // after moving a band.
            DropdownButton<int?>(
              value: lit,
              underline: const SizedBox.shrink(),
              borderRadius: BorderRadius.circular(Radii.small),
              onChanged: sound.equalizer
                  ? (i) {
                      if (i != null) run(() => notifier.usePreset(i));
                    }
                  : null,
              items: [
                for (final (i, name) in eq.presets.indexed)
                  DropdownMenuItem(value: i, child: Text(name)),
                if (lit == null)
                  const DropdownMenuItem(value: null, child: Text('Custom')),
              ],
            ),
            const SizedBox(width: 8),
            Switch(
              value: sound.equalizer,
              onChanged: (on) => run(() => notifier.setEqualizer(on)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final (band, hz) in eq.frequencies.indexed)
              if (band < sound.bands.length)
                Expanded(
                  child: EqualizerFader(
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
class EqualizerFader extends StatelessWidget {
  const EqualizerFader({
    super.key,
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

    int after(int step) => ((db + step) * 100).clamp(min, max);
    void nudge(int step) {
      if (after(step) != level) onChanged!(after(step));
    }

    String spoken(int step) => '${(after(step) / 100).round()} dB';

    return Semantics(
      label: '$label Hz',
      value: '$db dB',
      increasedValue: spoken(1),
      decreasedValue: spoken(-1),
      onIncrease: enabled ? () => nudge(1) : null,
      onDecrease: enabled ? () => nudge(-1) : null,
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
          Focus(
            canRequestFocus: enabled,
            onKeyEvent: (_, event) {
              final step = switch (event.logicalKey) {
                LogicalKeyboardKey.arrowUp => 1,
                LogicalKeyboardKey.arrowDown => -1,
                _ => 0,
              };
              if (step == 0 || !enabled) return KeyEventResult.ignored;
              if (event is! KeyUpEvent) nudge(step);
              return KeyEventResult.handled;
            },
            child: Builder(
              builder: (context) => GestureDetector(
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
                            // Reached with the Tab key.
                            border: Focus.of(context).hasFocus
                                ? Border.all(color: colors.onSurface, width: 2)
                                : null,
                            borderRadius: BorderRadius.circular(
                              Radii.small / 2,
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
          const SizedBox(height: 6),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }
}
