import 'dart:collection';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/friendly_error.dart';
import '../core/utils/song_filter.dart';
import '../models/song.dart';
import '../services/audio_permission.dart';
import '../services/library_scanner.dart';
import '../services/storage/settings_repository.dart';
import 'database_provider.dart';
import 'lyrics_script_provider.dart';
import 'player_provider.dart';

/// Every song in the database, including songs in hidden folders.
final allSongsProvider = StreamProvider<List<Song>>(
  (ref) => ref.watch(songRepositoryProvider).watchAll(),
);

/// The library: every song except hidden ones and those in hidden folders.
final songsProvider = Provider<AsyncValue<List<Song>>>((ref) {
  final hiddenFolders = ref.watch(hiddenFoldersProvider);
  final hiddenSongs = ref.watch(hiddenSongsProvider);
  return ref
      .watch(allSongsProvider)
      .whenData((songs) => visibleSongs(songs, hiddenSongs, hiddenFolders));
});

/// [songs] without the hidden ones and those in hidden folders.
List<Song> visibleSongs(
  List<Song> songs,
  Set<String> hiddenSongs,
  Set<String> hiddenFolders,
) => hiddenFolders.isEmpty && hiddenSongs.isEmpty
    ? songs
    : [
        for (final song in songs)
          if (!isHiddenSong(song.path, hiddenSongs, hiddenFolders)) song,
      ];

bool isHiddenSong(
  String path,
  Set<String> hiddenSongs,
  Set<String> hiddenFolders,
) => hiddenSongs.contains(path) || hiddenFolders.contains(p.dirname(path));

/// Takes songs out of the queue as soon as they are hidden (the playing
/// one plays on), so a hidden song never comes up next. Watch it once
/// (HomeScreen does).
final hiddenOutOfQueueProvider = Provider<void>((ref) {
  final hiddenSongs = ref.watch(hiddenSongsProvider);
  final hiddenFolders = ref.watch(hiddenFoldersProvider);
  if (hiddenSongs.isEmpty && hiddenFolders.isEmpty) return;
  ref
      .read(audioHandlerProvider)
      .removeUpcomingWhere(
        (song) => isHiddenSong(song.path, hiddenSongs, hiddenFolders),
      );
});

/// Each folder that holds songs, with how many, sorted by path.
final songFoldersProvider = Provider<Map<String, int>>((ref) {
  final counts = SplayTreeMap<String, int>();
  for (final song in ref.watch(allSongsProvider).value ?? const <Song>[]) {
    counts.update(p.dirname(song.path), (n) => n + 1, ifAbsent: () => 1);
  }
  return counts;
});

/// Folders whose songs the user hid in Settings.
final hiddenFoldersProvider = NotifierProvider<HiddenPaths, Set<String>>(
  () => HiddenPaths(
    (settings) => settings.getHiddenFolders(),
    (settings, folders) => settings.setHiddenFolders(folders),
  ),
);

/// Single songs the user hid (the files stay on the device).
final hiddenSongsProvider = NotifierProvider<HiddenPaths, Set<String>>(
  () => HiddenPaths(
    (settings) => settings.getHiddenSongs(),
    (settings, paths) => settings.setHiddenSongs(paths),
  ),
);

/// Songs whose "These lyrics look like romaji" hint was closed (LyricsView).
final romajiHintOffProvider = NotifierProvider<HiddenPaths, Set<String>>(
  () => HiddenPaths(
    (settings) => settings.getRomajiHintOff(),
    (settings, paths) => settings.setRomajiHintOff(paths),
  ),
);

/// Versions typed in by hand (Custom…) or found on songs, kept for the
/// version menu even when no song has them any more, so a version changed
/// by mistake needn't be typed again. Forgotten only from the menu's ✕.
final customVersionsProvider = NotifierProvider<HiddenPaths, Set<String>>(
  () => HiddenPaths(
    (settings) => settings.getCustomVersions(),
    (settings, versions) => settings.setCustomVersions(versions),
  ),
);

/// Moves what's kept by file path outside the songs table (hidden flag,
/// romaji fixes and hint) from [from] to [to], after a rename or move.
Future<void> moveSongSettings(Ref ref, String from, String to) async {
  for (final provider in [hiddenSongsProvider, romajiHintOffProvider]) {
    if (ref.read(provider).contains(from)) {
      final paths = ref.read(provider.notifier);
      await paths.show([from]);
      await paths.hide([to]);
    }
  }
  await ref.read(settingsRepositoryProvider).moveRomajiFixes(from, to);
  await ref.read(settingsRepositoryProvider).moveSongSound(from, to);
  ref
    ..invalidate(romajiFixesProvider(from))
    ..invalidate(romajiFixesProvider(to));
}

/// A saved set of hidden folder or song paths.
class HiddenPaths extends Notifier<Set<String>> {
  HiddenPaths(this._load, this._save);

  final Future<Set<String>> Function(SettingsRepository) _load;
  final Future<void> Function(SettingsRepository, Set<String>) _save;

  @override
  Set<String> build() {
    _load(ref.read(settingsRepositoryProvider)).then((saved) {
      if (ref.mounted) state = saved;
    });
    return const {};
  }

  /// Hides [path], or shows it again.
  Future<void> toggle(String path) =>
      state.contains(path) ? show([path]) : hide([path]);

  Future<void> hide(Iterable<String> paths) => _set({...state, ...paths});

  Future<void> show(Iterable<String> paths) =>
      _set(state.difference(paths.toSet()));

  Future<void> _set(Set<String> paths) {
    state = paths;
    return _save(ref.read(settingsRepositoryProvider), paths);
  }
}

/// Text typed in the library search field.
final librarySearchProvider = NotifierProvider<LibrarySearch, String>(
  LibrarySearch.new,
);

class LibrarySearch extends Notifier<String> {
  @override
  String build() => '';

  void set(String query) => state = query;
}

/// Counts Ctrl+F presses. The home screen and library listen to it to open
/// the search field.
final searchRequestProvider = NotifierProvider<SearchRequest, int>(
  SearchRequest.new,
);

class SearchRequest extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}

/// How the library is sorted. Saved, so it stays after a restart.
final librarySortProvider = NotifierProvider<LibrarySort, SortOptions>(
  LibrarySort.new,
);

class LibrarySort extends Notifier<SortOptions> {
  @override
  SortOptions build() {
    _load();
    return const SortOptions();
  }

  Future<void> _load() async {
    final raw = await ref.read(settingsRepositoryProvider).getLibrarySort();
    if (raw == null || !ref.mounted) return;
    try {
      state = SortOptions.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on FormatException {
      // Unreadable: keep the default.
    }
  }

  Future<void> set(SortOptions options) async {
    state = options;
    await ref
        .read(settingsRepositoryProvider)
        .setLibrarySort(jsonEncode(options.toJson()));
  }

  /// A new random order.
  void shuffleAgain() => state = state.copyWith(seed: state.seed + 1);
}

/// The library as shown: filtered by the search text and sorted.
final visibleSongsProvider = Provider<List<Song>>(
  (ref) => filterAndSortSongs(
    ref.watch(songsProvider).value ?? const [],
    ref.watch(librarySearchProvider),
    ref.watch(librarySortProvider),
  ),
);

/// Songs marked with a heart, in the Library's sort order.
final favoriteSongsProvider = Provider<List<Song>>(
  (ref) => filterAndSortSongs(
    [
      for (final song in ref.watch(songsProvider).value ?? const <Song>[])
        if (song.isFavorite) song,
    ],
    '',
    ref.watch(librarySortProvider),
  ),
);

/// Whether the song at [path] is a favorite, kept up to date from the
/// database (the player's copy of a song does not change).
final isFavoriteProvider = Provider.family<bool, String>(
  (ref, path) => ref.watch(
    allSongsProvider.select(
      (songs) =>
          songs.value?.any((s) => s.path == path && s.isFavorite) ?? false,
    ),
  ),
);

/// Keeps the media panel's heart in step with the playing song, and lets
/// it mark the song. Watch it once (HomeScreen does).
final mediaFavoriteProvider = Provider<void>((ref) {
  final handler = ref.watch(audioHandlerProvider);
  final path = ref.watch(currentSongProvider).value?.path;
  final favorite = path != null && ref.watch(isFavoriteProvider(path));
  handler
    ..favorite = favorite
    ..onFavoriteTap = path == null
        ? null
        : () => ref.read(songRepositoryProvider).setFavorite(path, !favorite);
});

class LibraryState {
  const LibraryState({
    this.folders = const [],
    this.isScanning = false,
    this.message,
    this.progress,
  });

  /// Folders the user chose. Saved, so the app can rescan them later.
  final List<String> folders;
  final bool isScanning;

  /// One-off message for the UI (shown as a snackbar), e.g. a denied
  /// permission or the result of a scan.
  final String? message;

  /// While scanning: songs read out of songs found. Null before the files
  /// are counted, and when not scanning.
  final ({int done, int total})? progress;

  LibraryState copyWith({
    List<String>? folders,
    bool? isScanning,
    String? message,
    ({int done, int total})? progress,
  }) {
    final scanning = isScanning ?? this.isScanning;
    return LibraryState(
      folders: folders ?? this.folders,
      isScanning: scanning,
      message: message,
      // Kept while the scan goes on, dropped when it ends.
      progress: scanning ? progress ?? this.progress : null,
    );
  }
}

final libraryScannerProvider = Provider((ref) => const LibraryScanner());

/// Where the scanner saves cover images.
Future<String> coverCacheDir() async =>
    p.join((await getApplicationCacheDirectory()).path, 'covers');

/// Shown when the audio permission is denied; the UI adds a Settings button.
const permissionDeniedMessage =
    'OffBeat needs permission to read your music files.';

final libraryProvider = NotifierProvider<LibraryNotifier, LibraryState>(
  LibraryNotifier.new,
);

/// Manages the music folders and scanning. The songs themselves live in the
/// database ([songsProvider]), so the app opens without scanning again.
class LibraryNotifier extends Notifier<LibraryState> {
  @override
  LibraryState build() {
    // Songs downloaded while OffBeat was in the background show up when
    // the user comes back.
    final lifecycle = AppLifecycleListener(onRestart: quietRescan);
    ref.onDispose(lifecycle.dispose);
    _loadFolders();
    return const LibraryState();
  }

  Future<void> _loadFolders() async {
    final folders = await ref
        .read(settingsRepositoryProvider)
        .getMusicFolders();
    if (!ref.mounted) return;
    state = state.copyWith(folders: folders);
    await quietRescan();
  }

  DateTime? _lastQuietScan;

  /// Rescans when the app opens or comes back, at most once a minute. It
  /// never asks for permission, and only tells the user when songs were
  /// added or removed.
  Future<void> quietRescan() async {
    final now = DateTime.now();
    if (_lastQuietScan case final last?
        when now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    _lastQuietScan = now;
    if (state.folders.isEmpty || !await hasAudioPermission()) return;
    await _scan(state.folders, quiet: true);
  }

  /// Scans the default folders (all of the internal storage on Android,
  /// the user's Music folder on Windows).
  Future<void> scanDefaultFolders() async {
    if (!await _ensurePermission()) return;

    final folders = defaultMusicFolders();
    if (folders.isEmpty) {
      state = state.copyWith(
        message: 'No music folder found. Choose a folder instead.',
      );
      return;
    }
    // Saved folders inside the new ones would only be walked twice.
    final kept = state.folders.where(
      (f) => !folders.any((d) => p.equals(d, f) || p.isWithin(d, f)),
    );
    await _scan([...kept, ...folders]);
  }

  /// Lets the user pick a folder, then adds it to the library.
  Future<void> addFolder() async {
    if (!await _ensurePermission()) return;

    final folder = await FilePicker.getDirectoryPath(
      dialogTitle: 'Choose a music folder',
    );
    if (folder == null) return; // User cancelled.

    await _scan({...state.folders, folder}.toList());
  }

  /// Scans [folder] too (added unless a saved folder already holds it),
  /// e.g. after songs were copied into it from the other device.
  Future<void> includeFolder(String folder) async {
    final covered = state.folders.any(
      (f) => p.equals(f, folder) || p.isWithin(f, folder),
    );
    await _scan(covered ? state.folders : [...state.folders, folder]);
  }

  /// Stops using [folder]; its songs leave the library.
  Future<void> removeFolder(String folder) async {
    final folders = state.folders.where((f) => f != folder).toList();
    await _scan(folders);
  }

  /// Scans the saved folders again: adds new MP3 files and removes deleted
  /// ones.
  Future<void> rescan() async {
    if (state.folders.isEmpty) return;
    if (!await _ensurePermission()) return;
    await _scan(state.folders);
  }

  Future<bool> _ensurePermission() async {
    final granted = await requestAudioPermission();
    if (!granted) {
      state = state.copyWith(message: permissionDeniedMessage);
    }
    return granted;
  }

  Future<void> _scan(List<String> folders, {bool quiet = false}) async {
    if (state.isScanning) return;
    state = state.copyWith(folders: folders, isScanning: true);

    try {
      await ref.read(settingsRepositoryProvider).setMusicFolders(folders);
      final songs = ref.read(songRepositoryProvider);
      final scanned = await ref
          .read(libraryScannerProvider)
          .scan(
            folders,
            coverDir: await coverCacheDir(),
            known: {for (final song in await songs.getAll()) song.path: song},
            // Pulling to refresh reads every tag again; quiet rescans only
            // read new songs.
            reread: !quiet,
            onProgress: (done, total) {
              if (ref.mounted && state.isScanning) {
                state = state.copyWith(progress: (done: done, total: total));
              }
            },
          );
      // Finding nothing at all more likely means the storage wasn't ready
      // than that every song was deleted; keep them and their playlists.
      if (scanned.isEmpty) {
        state = state.copyWith(
          isScanning: false,
          message: quiet ? null : 'No music files found in these folders.',
        );
        return;
      }
      final result = await songs.sync(scanned);
      for (final (from, to) in result.moved) {
        await moveSongSettings(ref, from, to);
      }

      state = state.copyWith(
        isScanning: false,
        message: switch (result) {
          (added: 0, removed: 0, moved: []) =>
            quiet ? null : 'Library is up to date.',
          (:final added, :final removed, :final moved) =>
            [
                  if (added > 0) 'added ${_songs(added)}',
                  if (removed > 0) 'removed ${_songs(removed)}',
                  if (moved.isNotEmpty) 'found ${_songs(moved.length)} moved',
                ]
                .join(', ')
                .replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase()),
        },
      );
    } catch (error) {
      state = state.copyWith(
        isScanning: false,
        message: quiet
            ? null
            : failureMessage("Couldn't scan the music folders.", error),
      );
    }
  }

  static String _songs(int count) => '$count ${count == 1 ? 'song' : 'songs'}';
}
