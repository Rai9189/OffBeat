import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/song.dart';
import '../services/audio_permission.dart';
import '../services/library_scanner.dart';

class LibraryState {
  const LibraryState({
    this.folders = const [],
    this.songs = const [],
    this.isScanning = false,
    this.message,
  });

  final List<String> folders;
  final List<Song> songs;
  final bool isScanning;

  /// One-off message for the UI (shown as a snackbar), e.g. a denied
  /// permission or an empty scan result.
  final String? message;

  LibraryState copyWith({
    List<String>? folders,
    List<Song>? songs,
    bool? isScanning,
    String? message,
  }) {
    return LibraryState(
      folders: folders ?? this.folders,
      songs: songs ?? this.songs,
      isScanning: isScanning ?? this.isScanning,
      message: message,
    );
  }
}

final libraryScannerProvider = Provider((ref) => const LibraryScanner());

final libraryProvider = NotifierProvider<LibraryNotifier, LibraryState>(
  LibraryNotifier.new,
);

class LibraryNotifier extends Notifier<LibraryState> {
  @override
  LibraryState build() => const LibraryState();

  /// Scans the usual music folders (Music and Download on Android,
  /// the user's Music folder on Windows).
  Future<void> scanDefaultFolders() async {
    if (!await _ensurePermission()) return;

    final folders = defaultMusicFolders();
    if (folders.isEmpty) {
      state = state.copyWith(
        message: 'No Music or Download folder found. Choose a folder instead.',
      );
      return;
    }
    await _scan({...state.folders, ...folders}.toList());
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

  /// Scans the current folders again, e.g. after adding new MP3 files.
  Future<void> rescan() async {
    if (state.folders.isEmpty) return;
    if (!await _ensurePermission()) return;
    await _scan(state.folders);
  }

  Future<bool> _ensurePermission() async {
    final granted = await requestAudioPermission();
    if (!granted) {
      state = state.copyWith(
        message: 'OffBeat needs permission to read your music files.',
      );
    }
    return granted;
  }

  Future<void> _scan(List<String> folders) async {
    state = state.copyWith(folders: folders, isScanning: true);
    final cacheDir = await getApplicationCacheDirectory();
    final songs = await ref
        .read(libraryScannerProvider)
        .scan(folders, coverDir: p.join(cacheDir.path, 'covers'));
    state = state.copyWith(
      songs: songs,
      isScanning: false,
      message: songs.isEmpty ? 'No MP3 files found in these folders.' : null,
    );
  }
}
