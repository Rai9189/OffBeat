import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/friendly_error.dart';
import '../core/utils/problem_log.dart';
import '../models/song.dart';
import '../services/downloader.dart';
import 'database_provider.dart';
import 'library_provider.dart';
import 'sync_provider.dart';

/// Settings › Library › Edit after downloading: opens Edit song for each
/// finished download, to fix its title, artist or cover straight away.
final editAfterDownloadProvider = NotifierProvider<EditAfterDownload, bool>(
  EditAfterDownload.new,
);

class EditAfterDownload extends Notifier<bool> {
  @override
  bool build() {
    ref.read(settingsRepositoryProvider).getEditAfterDownload().then((on) {
      if (ref.mounted) state = on;
    });
    return false;
  }

  Future<void> set(bool enabled) async {
    state = enabled;
    await ref.read(settingsRepositoryProvider).setEditAfterDownload(enabled);
  }
}

/// A finished download to open in Edit song (the laptop layout opens it,
/// then sets this back to null).
final downloadToEditProvider = NotifierProvider<DownloadToEdit, Song?>(
  DownloadToEdit.new,
);

class DownloadToEdit extends Notifier<Song?> {
  @override
  Song? build() => null;

  void set(Song? song) => state = song;
}

/// One song asked for on the Download page.
class DownloadJob {
  const DownloadJob({
    required this.id,
    required this.url,
    required this.title,
    this.thumbnail,
    this.edit = false,
    this.progress,
    this.error,
    this.details,
    this.file,
  });

  final int id;
  final String url;
  final String title;
  final String? thumbnail;

  /// Asked for with "Download & edit": opens Edit song when done.
  final bool edit;

  /// 0..1 while downloading; null while waiting.
  final double? progress;

  /// Why it failed, shown as it is.
  final String? error;

  /// What went wrong in full, for Details.
  final String? details;

  /// Where it was saved, once done.
  final String? file;

  bool get done => file != null;
  bool get failed => error != null;
  bool get waiting => progress == null && !done && !failed;

  DownloadJob copyWith({
    String? title,
    String? thumbnail,
    double? progress,
    String? error,
    String? details,
    String? file,
  }) => DownloadJob(
    id: id,
    url: url,
    title: title ?? this.title,
    thumbnail: thumbnail ?? this.thumbnail,
    edit: edit,
    progress: progress ?? this.progress,
    error: error ?? this.error,
    details: details ?? this.details,
    file: file ?? this.file,
  );
}

/// The downloads, newest first, and what the tools are doing the first
/// time (fetching yt-dlp and deno).
class DownloadState {
  const DownloadState({this.jobs = const [], this.status});

  final List<DownloadJob> jobs;
  final String? status;
}

/// Downloads on the laptop (services/downloader.dart). Lives as long as the
/// app, so leaving the page doesn't stop them. One at a time, in order.
final downloadProvider = NotifierProvider<Downloads, DownloadState>(
  Downloads.new,
);

class Downloads extends Notifier<DownloadState> {
  Downloader? _downloader;
  Future<void>? _preparing;
  Process? _running;
  int? _runningId;
  var _nextId = 0;
  bool _working = false;

  @override
  DownloadState build() {
    ref.onDispose(() => _running?.kill());
    return const DownloadState();
  }

  void _status(String? status) =>
      state = DownloadState(jobs: state.jobs, status: status);

  void _update(int id, DownloadJob Function(DownloadJob job) change) =>
      state = DownloadState(
        jobs: [for (final job in state.jobs) job.id == id ? change(job) : job],
        status: state.status,
      );

  /// yt-dlp and deno, fetched the first time.
  Future<Downloader> _tools() async {
    final downloader = _downloader ??= Downloader(
      p.join((await getApplicationSupportDirectory()).path, 'tools'),
    );
    try {
      await (_preparing ??= downloader.prepare(status: _status));
    } catch (error) {
      _preparing = null;
      await logProblem('Download tools setup', error);
      rethrow;
    } finally {
      _status(null);
    }
    return downloader;
  }

  /// Videos on YouTube for [query].
  Future<List<VideoResult>> search(String query) async {
    final downloader = await _tools();
    try {
      return await downloader.search(query);
    } catch (error) {
      await logProblem('Download search', error);
      rethrow;
    }
  }

  /// Downloads [url] after those already waiting; with [edit], opens it
  /// in Edit song when done.
  void add(String url, String title, {String? thumbnail, bool edit = false}) {
    state = DownloadState(
      jobs: [
        DownloadJob(
          id: _nextId++,
          url: url,
          title: title,
          thumbnail: thumbnail,
          edit: edit,
        ),
        ...state.jobs,
      ],
      status: state.status,
    );
    unawaited(_work());
  }

  /// Stops [job] (or takes it out of the line) and forgets it.
  void remove(DownloadJob job) {
    if (job.id == _runningId) _running?.kill();
    state = DownloadState(
      jobs: [
        for (final j in state.jobs)
          if (j.id != job.id) j,
      ],
      status: state.status,
    );
  }

  /// Tries a failed download again.
  void retry(DownloadJob job) {
    remove(job);
    add(job.url, job.title, thumbnail: job.thumbnail, edit: job.edit);
  }

  /// The library's song for a downloaded [file], once it's in.
  Future<Song?> songAt(String file) async {
    final songs = await ref.read(songRepositoryProvider).getAll();
    return songs.where((s) => p.equals(s.path, file)).firstOrNull;
  }

  Future<void> _work() async {
    if (_working) return;
    _working = true;
    try {
      while (true) {
        // The oldest waiting one: jobs are newest first.
        final job = state.jobs.reversed.where((j) => j.waiting).firstOrNull;
        if (job == null) break;
        _runningId = job.id;
        _update(job.id, (j) => j.copyWith(progress: 0));
        try {
          final downloader = await _tools();
          final folder = await ref.read(inboxProvider.notifier).folder;
          final file = await downloader.download(
            job.url,
            folder,
            progress: (done) =>
                _update(job.id, (j) => j.copyWith(progress: done)),
            started: (process) => _running = process,
            found: (title, thumbnail) => _update(
              job.id,
              (j) => j.copyWith(
                // A pasted link showed the link until now.
                title: j.title == j.url ? title : null,
                thumbnail: thumbnail,
              ),
            ),
          );
          // Into the library (and so to the phone's Sync page) before it
          // shows as done, so Play and Edit find it.
          await ref.read(libraryProvider.notifier).includeFolder(folder);
          _update(job.id, (j) => j.copyWith(progress: 1, file: file));
          if (job.edit || ref.read(editAfterDownloadProvider)) {
            final song = await songAt(file);
            if (song != null) {
              ref.read(downloadToEditProvider.notifier).set(song);
            }
          }
        } catch (error) {
          // Stopped with remove(): it's gone already.
          if (state.jobs.any((j) => j.id == job.id)) {
            await logProblem('Download of ${job.url}', error);
          }
          _update(
            job.id,
            (j) => j.copyWith(
              error: failureMessage("Couldn't download.", error),
              details: problemDetails(error),
            ),
          );
        } finally {
          _running = null;
          _runningId = null;
        }
      }
    } finally {
      _working = false;
    }
  }
}
