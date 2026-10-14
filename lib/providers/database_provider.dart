import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/storage/database.dart';
import '../services/storage/playlist_repository.dart';
import '../services/storage/settings_repository.dart';
import '../services/storage/song_repository.dart';

/// The app's SQLite database. Tests override it with an in-memory one.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final songRepositoryProvider = Provider(
  (ref) => SongRepository(ref.watch(databaseProvider)),
);

final playlistRepositoryProvider = Provider(
  (ref) => PlaylistRepository(ref.watch(databaseProvider)),
);

final settingsRepositoryProvider = Provider(
  (ref) => SettingsRepository(ref.watch(databaseProvider)),
);
