import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../core/utils/friendly_error.dart';
import '../core/utils/problem_log.dart';

import 'cover_search.dart';
import 'mp4_flatten.dart';
import 'tag_writer.dart';

/// Downloading songs from YouTube (and other sites yt-dlp knows) on the
/// laptop, with yt-dlp. It and deno, the JavaScript runtime yt-dlp needs
/// for YouTube, are fetched from their GitHub releases the first time and
/// checked against the releases' SHA-256 sums. No ffmpeg: the audio comes
/// as M4A and Windows' own remux (windows/runner/remux.cpp) tidies it.
class Downloader {
  Downloader(this.toolsDir);

  /// Where yt-dlp.exe and deno.exe are kept (the app's support folder).
  final String toolsDir;

  String get ytDlp => p.join(toolsDir, 'yt-dlp.exe');
  String get deno => p.join(toolsDir, 'deno.exe');
  String get _updated => p.join(toolsDir, 'updated');

  static const _ytDlpRelease =
      'https://github.com/yt-dlp/yt-dlp/releases/latest/download';
  static const _denoZip =
      'https://github.com/denoland/deno/releases/latest/download/'
      'deno-x86_64-pc-windows-msvc.zip';

  /// yt-dlp and deno are tens of MB; this leaves room for them to grow.
  static const _maxTool = 400 << 20;

  Future<bool> get ready async =>
      await File(ytDlp).exists() && await File(deno).exists();

  /// Fetches the tools when missing; [status] says which one, for the
  /// first time it takes a while. Then, once a week, lets yt-dlp update
  /// itself, as YouTube changes often.
  Future<void> prepare({void Function(String status)? status}) async {
    var step = 'Making the tools folder $toolsDir';
    try {
      await _prepare(status, (now) => step = now);
    } on DownloadException catch (error) {
      if (error.details != null) rethrow;
      throw DownloadException(error.message, details: '$step: $error');
    } catch (error) {
      throw DownloadException(
        errorReason(error) ?? "The download tools couldn't be set up.",
        details: '$step: $error',
      );
    }
  }

  Future<void> _prepare(
    void Function(String status)? status,
    void Function(String step) step,
  ) async {
    await Directory(toolsDir).create(recursive: true);
    if (!await File(ytDlp).exists()) {
      status?.call('Getting yt-dlp…');
      step('Getting yt-dlp from $_ytDlpRelease');
      final sums = utf8.decode(
        await downloadBytes('$_ytDlpRelease/SHA2-256SUMS'),
      );
      final bytes = await downloadBytes(
        '$_ytDlpRelease/yt-dlp.exe',
        maxBytes: _maxTool,
      );
      _check(bytes, sumFor(sums, 'yt-dlp.exe'), 'yt-dlp');
      step('Saving $ytDlp');
      // Saved beside it first: a half-written yt-dlp.exe would otherwise
      // count as there, and never be fetched again.
      final part = File('$ytDlp.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(ytDlp);
      await File(_updated).writeAsString('${DateTime.now()}');
    }
    if (!await File(deno).exists()) {
      status?.call('Getting deno…');
      step('Getting deno from $_denoZip');
      final sum = utf8.decode(await downloadBytes('$_denoZip.sha256sum'));
      final bytes = await downloadBytes(_denoZip, maxBytes: _maxTool);
      _check(bytes, sumFor(sum, null), 'deno');
      final zip = p.join(toolsDir, 'deno.zip');
      await File(zip).writeAsBytes(bytes);
      // Unpacked into a folder of its own, then moved in whole: a broken
      // unpack must not leave a half deno.exe that counts as there.
      final unpacked = Directory(p.join(toolsDir, 'deno-unpack'));
      if (await unpacked.exists()) await unpacked.delete(recursive: true);
      await unpacked.create();
      // Windows' own tar opens zip files.
      step('Unpacking $zip');
      final unzip = await Process.run('tar', ['-xf', zip, '-C', unpacked.path]);
      await File(zip).delete();
      final unpackedDeno = File(p.join(unpacked.path, 'deno.exe'));
      final there = await unpackedDeno.exists();
      if (unzip.exitCode == 0 && there) await unpackedDeno.rename(deno);
      await unpacked.delete(recursive: true);
      if (unzip.exitCode != 0 || !there) {
        throw DownloadException(
          "The download tools couldn't be set up.",
          details:
              'Unpacking deno: tar exit ${unzip.exitCode}, '
              'deno.exe there: $there\n'
              '${unzip.stderr}',
        );
      }
    }
    final stamp = File(_updated);
    final last = await stamp.exists()
        ? DateTime.tryParse(await stamp.readAsString())
        : null;
    if (last == null ||
        DateTime.now().difference(last) > const Duration(days: 7)) {
      status?.call('Updating yt-dlp…');
      step('Updating yt-dlp');
      // A failed update keeps the old yt-dlp, which may still work.
      await Process.run(ytDlp, ['-U']);
      await stamp.writeAsString('${DateTime.now()}');
    }
  }

  static void _check(List<int> bytes, String? expected, String what) {
    if (expected == null || sha256.convert(bytes).toString() != expected) {
      throw DownloadException(
        "$what didn't match its published checksum, so it wasn't kept.",
      );
    }
  }

  /// UTF-8 output: otherwise Windows' old code page turns "é" in a title
  /// into a byte that isn't UTF-8, and reading it failed.
  /// --ignore-config: only these options count, whatever yt-dlp config
  /// files are on the computer.
  List<String> get _common => [
    '--ignore-config',
    '--no-warnings',
    '--encoding',
    'utf-8',
    '--js-runtimes',
    'deno:$deno',
  ];

  /// Reads yt-dlp's output without failing on a stray byte.
  static const _text = Utf8Codec(allowMalformed: true);

  /// Videos on YouTube for [query]: the song's official audio first.
  Future<List<VideoResult>> search(String query) async {
    final result = await Process.run(
      ytDlp,
      [
        ..._common,
        '--flat-playlist',
        '--dump-single-json',
        'ytsearch15:$query',
      ],
      stdoutEncoding: _text,
      stderrEncoding: _text,
    );
    if (result.exitCode != 0) {
      debugPrint('yt-dlp search: ${result.stderr}');
      throw DownloadException(
        errorOf(result.stderr as String),
        details: 'yt-dlp search, exit ${result.exitCode}:\n${result.stderr}',
      );
    }
    return rankResults(parseSearch(result.stdout as String));
  }

  /// Downloads the audio of [url] into [folder] as a tagged M4A (or MP3,
  /// for sites that only have that), named "Artist - Title". [progress]
  /// gets 0..1. [started] gets the process, to stop it. Returns the file.
  Future<String> download(
    String url,
    String folder, {
    void Function(double progress)? progress,
    void Function(Process process)? started,
    void Function(String title, String? thumbnail)? found,
  }) async {
    final temp = await Directory.systemTemp.createTemp('offbeat-dl');
    try {
      final process = await Process.start(ytDlp, [
        ..._common,
        '--no-playlist',
        '--no-part',
        '--no-mtime',
        '--fixup',
        'never',
        '-f',
        'bestaudio[ext=m4a]/bestaudio[ext=mp3]',
        '--dump-json',
        '--no-simulate',
        '--progress',
        '--newline',
        '--progress-template',
        'download:%(progress._percent_str)s',
        '-o',
        p.join(temp.path, 'audio.%(ext)s'),
        // Ends the options: the address can never be read as one.
        '--',
        url,
      ]);
      started?.call(process);
      Map<String, dynamic>? info;
      final errors = StringBuffer();
      final err = process.stderr.transform(_text.decoder).forEach(errors.write);
      await process.stdout
          .transform(_text.decoder)
          .transform(const LineSplitter())
          .forEach((line) {
            if (line.startsWith('{')) {
              final details = info = jsonDecode(line) as Map<String, dynamic>;
              // A pasted link gets its real title and picture now.
              found?.call(
                details['title'] as String? ?? url,
                details['thumbnail'] as String?,
              );
            } else if (parsePercent(line) case final done?) {
              progress?.call(done);
            }
          });
      await err;
      final code = await process.exitCode;
      if (code != 0 || info == null) {
        debugPrint('yt-dlp download: $errors');
        throw DownloadException(
          errorOf(errors.toString()),
          details: 'yt-dlp download, exit $code:\n$errors',
        );
      }
      final audio = temp.listSync().whereType<File>().firstOrNull;
      if (audio == null) {
        throw const DownloadException('No audio was found at this link.');
      }
      return await _finish(audio.path, info!, folder);
    } finally {
      await temp.delete(recursive: true).catchError((_) => temp);
    }
  }

  /// Puts the audio where it belongs: a plain M4A (Windows' remux), the
  /// title, artist and cover written in, under a free "Artist - Title".
  Future<String> _finish(
    String audio,
    Map<String, dynamic> info,
    String folder,
  ) async {
    final tags = tagsFromInfo(info);
    final ext = p.extension(audio).toLowerCase();
    var source = audio;
    if (ext == '.m4a') {
      // YouTube's audio sometimes comes in pieces (fragmented), which
      // Windows can't read: put together first.
      final whole = p.join(p.dirname(audio), 'whole.m4a');
      if (await Isolate.run(() => flattenMp4File(audio, whole))) {
        source = whole;
      }
      final plain = p.join(p.dirname(audio), 'plain.m4a');
      try {
        await const MethodChannel('offbeat/remux')
            .invokeMethod<void>('toM4a', {'from': source, 'to': plain});
        source = plain;
      } on PlatformException {
        // Not tidied: it still plays; tags may not go in.
      }
    }
    final cover = await _cover(info);
    await Isolate.run(
      () => writeTags(
        source,
        SongTags(title: tags.title, artist: tags.artist, album: tags.album),
        cover: cover,
      ),
    ).catchError((_) {});
    await Directory(folder).create(recursive: true);
    final target = freePath(
      folder,
      safeFileName(
        tags.artist == null ? tags.title : '${tags.artist} - ${tags.title}',
      ),
      ext,
    );
    await File(source).copy(target);
    return target;
  }

  /// The video's picture, cut to a square around its middle (where the
  /// album art sits in music videos), as a JPEG.
  Future<CoverChange?> _cover(Map<String, dynamic> info) async {
    final url = info['thumbnail'];
    if (url is! String) return null;
    try {
      final bytes = await downloadBytes(url);
      final jpeg = await Isolate.run(() => squareJpeg(bytes));
      return jpeg == null ? null : CoverChange.image(jpeg, 'image/jpeg');
    } catch (_) {
      return null;
    }
  }
}

/// Something went wrong downloading; [message] is shown as it is.
class DownloadException implements Exception, UserFacingError, DetailedError {
  const DownloadException(this.message, {this.details});

  @override
  final String message;

  @override
  final String? details;

  @override
  String toString() => message;
}

/// One video found: its link, and what to show for it.
typedef VideoResult = ({
  String url,
  String title,
  String channel,
  Duration? duration,

  /// A small picture of the video, to tell versions apart.
  String? thumbnail,
});

/// Just the song: "Official Audio", or a "- Topic" channel (YouTube
/// Music's own uploads). Anything else is a video, which may have an intro
/// or noise.
bool isAudioOnly(VideoResult r) =>
    r.channel.endsWith(' - Topic') ||
    RegExp(
      r'official\s+audio|audio\s+only',
      caseSensitive: false,
    ).hasMatch(r.title);

/// The checksum for [file] in a checksums file ("hash  name" lines), or
/// the first hash in it when [file] is null (deno's "Hash : ..." file).
String? sumFor(String sums, String? file) {
  for (final line in const LineSplitter().convert(sums)) {
    final hash = RegExp(r'\b[0-9a-fA-F]{64}\b').firstMatch(line)?[0];
    if (hash == null) continue;
    if (file == null || line.trim().endsWith(' $file')) {
      return hash.toLowerCase();
    }
  }
  return null;
}

/// The videos in yt-dlp's flat search output.
List<VideoResult> parseSearch(String json) {
  final entries = (jsonDecode(json) as Map<String, dynamic>)['entries'];
  if (entries is! List) return const [];
  return [
    for (final entry in entries.cast<Map<String, dynamic>>())
      if (entry['id'] case final String id)
        (
          url: entry['url'] as String? ?? 'https://www.youtube.com/watch?v=$id',
          title: entry['title'] as String? ?? id,
          channel:
              entry['channel'] as String? ?? entry['uploader'] as String? ?? '',
          duration: switch (entry['duration']) {
            final num seconds => Duration(seconds: seconds.round()),
            _ => null,
          },
          thumbnail: _thumbnail(entry['thumbnails']),
        ),
  ];
}

/// The thumbnail closest to 360 px wide: sharp in a list, quick to load.
String? _thumbnail(Object? thumbnails) {
  if (thumbnails is! List) return null;
  String? best;
  var off = 1 << 30;
  for (final t in thumbnails.whereType<Map<String, dynamic>>()) {
    final url = t['url'];
    if (url is! String) continue;
    final width = t['width'];
    final distance = width is num ? (width - 360).abs().toInt() : 1 << 29;
    if (distance < off) {
      off = distance;
      best = url;
    }
  }
  return best;
}

/// [results] with the plain song first: "Official Audio" or a "- Topic"
/// channel (YouTube Music's own uploads), then the rest as YouTube had
/// them. Music videos have intros and noise.
List<VideoResult> rankResults(List<VideoResult> results) => [
  ...results.where(isAudioOnly),
  ...results.where((r) => !isAudioOnly(r)),
];

/// "45.3%" from a progress line, as 0..1; null for other lines.
double? parsePercent(String line) {
  final match = RegExp(r'(\d+(?:\.\d+)?)%').firstMatch(line);
  if (match == null) return null;
  return (double.parse(match[1]!) / 100).clamp(0.0, 1.0);
}

/// Why yt-dlp failed, from its "ERROR:" lines, in words for the user.
/// Its own text is often technical (`<urlopen error …>` and the like),
/// so only known cases get their own sentence.
String errorOf(String stderr) {
  final error = const LineSplitter()
      .convert(stderr)
      .where((l) => l.startsWith('ERROR:'))
      .join('\n')
      .toLowerCase();
  bool has(List<String> words) => words.any(error.contains);

  if (has([
    'getaddrinfo',
    'urlopen error',
    'transporterror',
    'timed out',
    'connection',
    'network is unreachable',
    'name resolution',
  ])) {
    return offlineReason;
  }
  if (has([
    'sign in to confirm your age',
    'age-restricted',
    'age restricted',
  ])) {
    return "This video is age-restricted, so it can't be downloaded.";
  }
  if (has(['private video', 'video unavailable', 'not available', 'removed'])) {
    return "This video isn't available.";
  }
  if (has(['unsupported url', 'is not a valid url'])) {
    return "This site isn't supported. Try a link from YouTube, SoundCloud "
        'or another music or video site.';
  }
  if (has(['http error 403', 'http error 429', 'sign in to confirm'])) {
    return 'YouTube refused the download. Try again later.';
  }
  return 'Check the link and your internet, then try again.';
}

/// Title, artist and album for a downloaded video: the song's own details
/// when the site has them (YouTube Music does), else "Artist - Title" in
/// the video's title, else the channel. Bracketed extras like
/// "(Official Video)" are dropped.
({String title, String? artist, String? album}) tagsFromInfo(
  Map<String, dynamic> info,
) {
  String? text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;
  String clean(String s) => s
      .replaceAll(
        RegExp(
          r'\s*[\(\[][^\)\]]*(official|video|audio|lyrics?|mv|m/v|hd|4k)'
          r'[^\)\]]*[\)\]]',
          caseSensitive: false,
        ),
        '',
      )
      .trim();

  final artists = info['artists'];
  final artist =
      (artists is List && artists.isNotEmpty ? text(artists.first) : null) ??
      text(info['artist']) ??
      text(info['creator']);
  final album = text(info['album']);
  if (text(info['track']) case final track?) {
    return (title: clean(track), artist: artist, album: album);
  }
  final title = clean(text(info['title']) ?? 'Download');
  final dash = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(title);
  if (artist == null && dash != null) {
    return (title: dash[2]!.trim(), artist: dash[1]!.trim(), album: album);
  }
  final channel = text(info['channel']) ?? text(info['uploader']);
  return (
    title: title,
    artist: artist ?? channel?.replaceFirst(RegExp(r'\s*-\s*Topic$'), ''),
    album: album,
  );
}

/// [name] without characters Windows doesn't allow in file names.
String safeFileName(String name) {
  final safe = name
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'[. ]+$'), '');
  return safe.isEmpty ? 'Download' : safe;
}

/// A path in [folder] for [name][ext] that isn't taken: "Name (2).m4a"...
String freePath(String folder, String name, String ext) {
  var path = p.join(folder, '$name$ext');
  for (var n = 2; File(path).existsSync(); n++) {
    path = p.join(folder, '$name ($n)$ext');
  }
  return path;
}

/// [bytes] (any picture) cut to the square in its middle, as a JPEG at most
/// 1000 px; null when it can't be read.
Uint8List? squareJpeg(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return null;
  final side = image.width < image.height ? image.width : image.height;
  var square = img.copyCrop(
    image,
    x: (image.width - side) ~/ 2,
    y: (image.height - side) ~/ 2,
    width: side,
    height: side,
  );
  if (side > 1000) square = img.copyResize(square, width: 1000, height: 1000);
  return img.encodeJpg(square, quality: 90);
}
