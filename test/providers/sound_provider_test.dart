import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/sound_provider.dart';
import 'package:offbeat/services/storage/database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const eq = (
    minLevel: -1500,
    maxLevel: 1500,
    frequencies: [60, 230, 14000],
    levels: [0, 0, 0],
    presets: ['Normal'],
  );

  test('settings survive a save and load', () {
    const settings = SoundSettings(
      equalizer: true,
      preset: 2,
      bands: [300, 0, -200],
      bass: 500,
    );
    final loaded = SoundSettings.fromJson(
      jsonDecode(jsonEncode(settings.toJson())) as Map<String, Object?>,
    );
    expect(loaded.toJson(), settings.toJson());
  });

  test('bass boost raises the low bands, also with the equalizer off', () {
    const bands = [300, 0, -200];
    expect(effectiveBands(const SoundSettings(bands: bands, bass: 500), eq), [
      750,
      750,
      0,
    ]);
    expect(
      effectiveBands(
        const SoundSettings(equalizer: true, bands: bands, bass: 1000),
        eq,
      ),
      [1500, 1500, -200],
    );
  });

  test('saved settings are put on a new audio session', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('offbeat/sound'), (
          call,
        ) async {
          calls.add('${call.method} ${call.arguments}');
          return null;
        });

    final db = AppDatabase(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    const saved = SoundSettings(bands: [600, -300, 0], bass: 200);
    await container
        .read(settingsRepositoryProvider)
        .setSoundEffects(jsonEncode(saved.toJson()));

    await container.read(soundSettingsProvider.notifier).applyAll(eq);

    expect(calls, [
      // Moved by 1 mB first, so the equalizer can't skip the real level.
      'setBandLevel {band: 0, level: 299}',
      'setBandLevel {band: 1, level: 299}',
      'setBandLevel {band: 2, level: -1}',
      'setBandLevel {band: 0, level: 300}',
      'setBandLevel {band: 1, level: 300}',
      'setBandLevel {band: 2, level: 0}',
      'setEqualizer {enabled: true}',
    ]);
  });

  test('big band jumps are eased in steps, slider moves are not', () {
    expect(rampSteps([0, 0], [100, -200]), 1);
    expect(rampSteps([0, 0], [600, 0]), 6);
    expect(rampSteps([600, 300], [0, 300]), 6);
  });
}
