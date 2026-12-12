import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/utils/friendly_error.dart';
import '../models/song.dart';
import '../providers/library_provider.dart';
import '../providers/song_editor_provider.dart';
import '../services/audio_permission.dart';
import '../services/library_check.dart';
import '../services/tag_writer.dart';
import '../widgets/toast.dart';
import 'settings_screen.dart';

/// Looks through the library for files that aren't what their name says
/// (M4A saved as .mp3, a ZIP named .wav) or can't be read, and offers to
/// fix or hide them. Nothing changes until a button is tapped.
class LibraryCheckScreen extends ConsumerStatefulWidget {
  const LibraryCheckScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const LibraryCheckScreen());

  @override
  ConsumerState<LibraryCheckScreen> createState() => _LibraryCheckState();
}

class _LibraryCheckState extends ConsumerState<LibraryCheckScreen> {
  List<FileCheck>? _problems;

  /// Music files in the music folders that the library doesn't have.
  List<LeftOut> _leftOut = const [];
  var _checked = 0;
  final _working = <String>{};

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    // Hidden songs are left out: they're already out of the way.
    await ref.read(allSongsProvider.future);
    final songs = ref.read(songsProvider).value ?? const <Song>[];
    final problems = await checkFiles([for (final s in songs) s.path]);
    final leftOut = await leftOutFiles(
      folders: ref.read(libraryProvider).folders,
      indexed: await indexedMp3Files(),
      library: {
        for (final s in ref.read(allSongsProvider).value ?? const <Song>[])
          s.path,
      },
    );
    if (mounted) {
      setState(() {
        _checked = songs.length;
        _problems = problems;
        _leftOut = leftOut;
      });
    }
  }

  Song? _song(String path) =>
      ref.read(songsProvider).value?.where((s) => s.path == path).firstOrNull;

  void _done(FileCheck check, String message) {
    if (!mounted) return;
    setState(() {
      _working.remove(check.path);
      _problems = [..._problems!]..remove(check);
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(toast(message));
  }

  /// Saves the song with its own tags, which turns an M4A named .mp3 into
  /// a real .m4a (the editor does the remux).
  Future<void> _fix(FileCheck check) async {
    final song = _song(check.path);
    if (song == null) return;
    setState(() => _working.add(check.path));
    try {
      final own = await _readTags(check.path);
      // Downloaded streams often have no tags at all; keep what the
      // library shows, so the fixed file is named like before.
      final tags = SongTags(
        title: own.title ?? song.title,
        version: own.version ?? song.version,
        artist:
            own.artist ??
            (song.artist == Song.unknownArtist ? null : song.artist),
        album: own.album ?? song.album,
        albumArtist: own.albumArtist,
        genre: own.genre,
        year: own.year ?? song.year,
        track: own.track,
        disc: own.disc,
        lyrics: own.lyrics,
      );
      await ref.read(songEditorProvider).save(song, tags);
      _done(check, 'Fixed "${song.title}"');
    } catch (error) {
      if (!mounted) return;
      setState(() => _working.remove(check.path));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(toast(failureMessage("Couldn't fix it.", error)));
    }
  }

  static Future<SongTags> _readTags(String path) =>
      Isolate.run(() => readTags(path));

  Future<void> _hide(FileCheck check) async {
    await ref.read(hiddenSongsProvider.notifier).hide([check.path]);
    _done(check, 'Hidden from the library');
  }

  @override
  Widget build(BuildContext context) {
    final problems = _problems;
    final wrong = [
      for (final c in problems ?? const <FileCheck>[])
        if (c.problem == FileProblem.wrongType) c,
    ];
    final unreadable = [
      for (final c in problems ?? const <FileCheck>[])
        if (c.problem == FileProblem.unreadable) c,
    ];
    final fine = _checked - (problems?.length ?? 0);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: settingsAppBar('Check library', busy: problems == null),
      body: ListView(
        children: [
          const SizedBox(height: 8),
          SettingsGroup(
            children: [
              ListTile(
                leading: problems == null
                    ? const SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_circle_outline_rounded),
                title: Text(
                  problems == null
                      ? 'Checking your music files…'
                      : '$fine ${fine == 1 ? 'song looks' : 'songs look'} fine',
                ),
              ),
            ],
          ),
          if (wrong.isNotEmpty) ...[
            SettingsSectionHeader('Wrong file type · ${wrong.length}'),
            SettingsGroup(children: [for (final c in wrong) _row(c)]),
          ],
          if (unreadable.isNotEmpty) ...[
            SettingsSectionHeader("Can't be read · ${unreadable.length}"),
            SettingsGroup(children: [for (final c in unreadable) _row(c)]),
          ],
          if (_leftOut.isNotEmpty) ...[
            SettingsSectionHeader('Not in your library · ${_leftOut.length}'),
            SettingsGroup(
              children: [
                for (final file in _leftOut)
                  ListTile(
                    leading: const Icon(Icons.music_off_outlined),
                    title: Text(
                      p.basename(file.path),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${p.basename(p.dirname(file.path))}\n${file.why}',
                    ),
                    isThreeLine: true,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _row(FileCheck check) {
    final ext = p.extension(check.path).toLowerCase();
    // Only an M4A in .mp3 can be fixed (remuxed on Android and Windows).
    final fixable =
        (Platform.isAndroid || Platform.isWindows) &&
        ext == '.mp3' &&
        check.holds == 'M4A';
    final busy = _working.contains(check.path);
    return ListTile(
      title: Text(
        _song(check.path)?.title ?? p.basename(check.path),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        check.problem == FileProblem.wrongType
            ? '$ext holds ${check.holds}'
            : "${p.basename(check.path)} · empty or unknown",
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: busy
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : fixable
          ? FilledButton(onPressed: () => _fix(check), child: const Text('Fix'))
          : OutlinedButton(
              onPressed: () => _hide(check),
              child: const Text('Hide'),
            ),
    );
  }
}
