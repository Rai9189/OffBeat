import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/theme.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../screens/crop_cover_screen.dart';
import 'cover_art.dart';
import 'dialogs.dart';
import 'glass.dart';

enum _CoverChoice { song, file, reset }

/// Change a playlist's cover: one of its songs' covers, a picture of the
/// user's own (cropped square), or back to the first song's.
Future<void> changePlaylistCover(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
  List<Song> songs,
) async {
  // One of each: an album's songs share a cover.
  final covers = {
    for (final song in songs)
      if (song.coverPath != null) song.coverPath!,
  }.toList();
  final choice = await showGlassSheet<_CoverChoice>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetTitle('Change cover'),
          if (covers.length > 1)
            ListTile(
              leading: const Icon(Icons.library_music_outlined),
              title: const Text('Use a song’s cover'),
              onTap: () => Navigator.pop(context, _CoverChoice.song),
            ),
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: Text(
              Platform.isAndroid ? 'Choose from gallery' : 'Choose image file',
            ),
            onTap: () => Navigator.pop(context, _CoverChoice.file),
          ),
          if (playlist.ownCover)
            ListTile(
              leading: const Icon(Icons.restart_alt_rounded),
              title: const Text('Use the first song’s cover'),
              onTap: () => Navigator.pop(context, _CoverChoice.reset),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  final repo = ref.read(playlistRepositoryProvider);

  switch (choice) {
    case _CoverChoice.song:
      final picked = await showGlassSheet<String>(
        context: context,
        maxWidth: 640,
        builder: (context) => _SongCovers(covers: covers),
      );
      if (picked == null) return;
      await repo.setCover(playlist.id, picked);
      await _dropOwnFile(playlist);
    case _CoverChoice.file:
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Choose a cover image',
        type: FileType.image,
      );
      if (files.isEmpty || !context.mounted) return;
      final image = await files.first.xFile.readAsBytes();
      if (!context.mounted) return;
      final square = await Navigator.of(context)
          .push(CropCoverScreen.route(image));
      if (square == null) return;
      final folder = Directory(
        p.join((await getApplicationSupportDirectory()).path, 'playlists'),
      );
      await folder.create(recursive: true);
      // A new name each time, so the old picture isn't shown from memory.
      final file = File(
        p.join(
          folder.path,
          '${playlist.id}-${DateTime.now().millisecondsSinceEpoch}.jpg',
        ),
      );
      await file.writeAsBytes(square);
      await repo.setCover(playlist.id, file.path);
      await _dropOwnFile(playlist);
    case _CoverChoice.reset:
      await repo.setCover(playlist.id, null);
      await _dropOwnFile(playlist);
  }
}

/// Deletes the picture the playlist used before, if it was the user's own
/// (a song's cover belongs to the song).
Future<void> _dropOwnFile(Playlist playlist) async {
  final old = playlist.coverPath;
  if (!playlist.ownCover || old == null) return;
  if (p.basename(p.dirname(old)) != 'playlists') return;
  try {
    await File(old).delete();
  } on FileSystemException {
    // Already gone.
  }
}

class _SongCovers extends StatelessWidget {
  const _SongCovers({required this.covers});

  final List<String> covers;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SheetTitle('Use a song’s cover'),
        Flexible(
          child: GridView.extent(
            shrinkWrap: true,
            maxCrossAxisExtent: 120,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            children: [
              for (final cover in covers)
                InkWell(
                  borderRadius: BorderRadius.circular(Radii.small),
                  onTap: () => Navigator.pop(context, cover),
                  child: CoverArt(coverPath: cover),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
