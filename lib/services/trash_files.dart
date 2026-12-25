import 'dart:io';

import 'package:path/path.dart' as p;

/// The files of deleted songs, in one folder of the app's own. Each is
/// named after its row in the database ("12.trash"), so no scan, here or
/// by another app, takes it for a song.
class TrashFiles {
  const TrashFiles(this.folder);

  final String folder;

  File fileOf(int id) => File(p.join(folder, '$id.trash'));

  /// Moves the file at [path] into the Trash.
  Future<void> put(int id, String path) async {
    await Directory(folder).create(recursive: true);
    await _move(File(path), fileOf(id).path);
  }

  /// Moves a file back to [path], or beside it when another file has that
  /// name by now. Returns where it went.
  Future<String> takeBack(int id, String path) async {
    var to = path;
    for (var n = 2; await File(to).exists(); n++) {
      to = p.join(
        p.dirname(path),
        '${p.basenameWithoutExtension(path)} ($n)${p.extension(path)}',
      );
    }
    await Directory(p.dirname(to)).create(recursive: true);
    await _move(fileOf(id), to);
    return to;
  }

  /// Deletes a file for good. Gone already is fine.
  Future<void> remove(int id) async {
    final file = fileOf(id);
    if (await file.exists()) await file.delete();
  }

  /// Renames, or copies where the two are on different disks. The original
  /// only goes once the copy is whole.
  static Future<void> _move(File from, String to) async {
    try {
      await from.rename(to);
      return;
    } on FileSystemException {
      if (!await from.exists()) rethrow;
    }
    final part = File('$to.part');
    try {
      final changed = await from.lastModified();
      await from.copy(part.path);
      if (await part.length() != await from.length()) {
        throw FileSystemException("The copy isn't whole", to);
      }
      try {
        await part.setLastModified(changed);
      } on FileSystemException {
        // Only its date.
      }
      await part.rename(to);
      try {
        await from.delete();
      } catch (_) {
        await File(to).delete();
        rethrow;
      }
    } catch (_) {
      if (await part.exists()) await part.delete();
      rethrow;
    }
  }
}
