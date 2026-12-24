import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/providers/natural_vocals_provider.dart';
import 'package:offbeat/providers/player_provider.dart';
import 'package:offbeat/providers/song_sound_provider.dart';
import 'package:offbeat/widgets/sound_sheet.dart';

class _Recorder extends SongSoundNotifier {
  final set = <double>[];

  @override
  bool build() => false;

  @override
  Future<void> setFormant(double semitones) async => set.add(semitones);
}

class _NaturalVocals extends NaturalVocalsNotifier {
  int prepared = 0;

  @override
  NaturalVocalsState build() => const NaturalVocalsState();

  @override
  Future<void> prepare() async => prepared++;
}

void main() {
  testWidgets('the voice colour is set only once the slider is let go', (
    tester,
  ) async {
    final sound = _Recorder();
    final vocals = _NaturalVocals();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          formantProvider.overrideWith((ref) => Stream.value(1)),
          songSoundProvider.overrideWith(() => sound),
          naturalVocalsProvider.overrideWith(() => vocals),
        ],
        child: const MaterialApp(home: Scaffold(body: VoiceColour())),
      ),
    );
    await tester.pumpAndSettle();
    if (find.byType(Slider).evaluate().isEmpty) {
      await tester.tap(find.text('Voice colour'));
      await tester.pumpAndSettle();
    }

    final slider = tester.getRect(find.byType(Slider));
    final finger = await tester.startGesture(slider.center);
    await finger.moveTo(slider.centerRight - const Offset(120, 0));
    await tester.pump();
    await finger.moveTo(slider.centerRight);
    await tester.pump(const Duration(seconds: 2));
    // It shows where the finger is, but nothing is set yet.
    expect(find.text('+6'), findsOneWidget);
    expect(sound.set, isEmpty);
    expect(vocals.prepared, greaterThan(0));

    await finger.up();
    await tester.pumpAndSettle();
    expect(sound.set, [6]);
  });

  testWidgets('opening the fold has the song ready already', (tester) async {
    final vocals = _NaturalVocals();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          formantProvider.overrideWith((ref) => Stream.value(0)),
          songSoundProvider.overrideWith(_Recorder.new),
          naturalVocalsProvider.overrideWith(() => vocals),
        ],
        child: const MaterialApp(home: Scaffold(body: VoiceColour())),
      ),
    );
    await tester.pumpAndSettle();
    expect(vocals.prepared, 0);
    await tester.tap(find.text('Voice colour'));
    await tester.pumpAndSettle();
    expect(vocals.prepared, 1);
    // Closing it asks for nothing.
    await tester.tap(find.text('Voice colour'));
    await tester.pumpAndSettle();
    expect(vocals.prepared, 1);
  });
}
