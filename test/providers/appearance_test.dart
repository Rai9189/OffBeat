import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/theme.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/theme_provider.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/storage/settings_repository.dart';

/// A fresh container on [db], with the saved look read in.
Future<ProviderContainer> _open(AppDatabase db) async {
  final container = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(db)],
  );
  container.listen(appearanceProvider, (_, _) {});
  // Lets the saved settings load.
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return container;
}

void main() {
  test('only OffBeat\'s own background copies are ever deleted', () async {
    expect(isOwnBackdropPhoto('/data/app/backdrop/backdrop-171.jpg'), isTrue);
    expect(isOwnBackdropPhoto(r'C:\App\backdrop\backdrop-171.jpg'), isTrue);
    expect(isOwnBackdropPhoto('/sdcard/Music/song.mp3'), isFalse);
    expect(isOwnBackdropPhoto('/data/app/backdrop/source.jpg'), isFalse);

    // A photo path from somewhere else, e.g. an old backup.
    final dir = Directory.systemTemp.createTempSync('offbeat_look');
    addTearDown(() => dir.deleteSync(recursive: true));
    final other = File('${dir.path}/keep.txt')..writeAsStringSync('mine');
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await SettingsRepository(db)
        .setBackdrop('{"kind":"photo","photo":${jsonEncode(other.path)}}');

    final look = await _open(db);
    addTearDown(look.dispose);
    await look
        .read(appearanceProvider.notifier)
        .setBackdrop(Backdrop.photo, photoPath: '${dir.path}/new.jpg');
    expect(other.existsSync(), isTrue);
  });

  test('the background and its settings are saved and read back', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final first = await _open(db);
    await first
        .read(appearanceProvider.notifier)
        .setBackdrop(Backdrop.cover, dim: 0.75);
    first.dispose();

    final again = await _open(db);
    addTearDown(again.dispose);
    final look = again.read(appearanceProvider);
    expect(look.backdrop, Backdrop.cover);
    expect(look.dim, 0.75);
    // A picture is always dark, whatever the mode says.
    expect(look.themeMode, ThemeMode.dark);
  });

  test('the old AMOLED skin becomes the Black background', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final settings = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await settings.read(settingsRepositoryProvider).setSkin('amoled');
    settings.dispose();

    final container = await _open(db);
    addTearDown(container.dispose);
    final look = container.read(appearanceProvider);
    expect(look.backdrop, Backdrop.black);
    expect(look.skin, Skin.amoled);
  });

  test('only pictures and patterns make the pages see-through', () {
    expect(
      [
        for (final kind in Backdrop.values)
          if (kind.isPicture) kind,
      ],
      [
        Backdrop.cover,
        Backdrop.photo,
        Backdrop.vinyl,
        Backdrop.grille,
        Backdrop.tape,
      ],
    );
    final theme = AppTheme.build(
      skin: Skin.standard,
      brightness: Brightness.dark,
      accent: OffBeatColors.accent,
      seeThrough: true,
    );
    expect(theme.scaffoldBackgroundColor, Colors.transparent);
  });
}
