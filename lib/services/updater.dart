import 'dart:convert';
import 'dart:io';

import 'cover_search.dart' show downloadBytes;

/// Where people download OffBeat by hand.
const releasesPage = 'https://github.com/Rai9189/OffBeat/releases/latest';

/// Where releases are looked up and downloaded. Only test builds change
/// them (--dart-define), to update from a made-up release.
const _latestRelease = String.fromEnvironment(
  'OFFBEAT_RELEASE',
  defaultValue: 'https://api.github.com/repos/Rai9189/OffBeat/releases/latest',
);
const _downloads = String.fromEnvironment(
  'OFFBEAT_DOWNLOADS',
  defaultValue: 'https://github.com/Rai9189/OffBeat/releases/download/',
);

/// A published version of OffBeat; [notes] is GitHub's text, in Markdown.
/// [file] is the download for this device, null when there's none the app
/// can check and install itself.
typedef Release = ({String version, String notes, ReleaseFile? file});

/// A release's download, and the [sha256] GitHub published for it.
typedef ReleaseFile = ({String name, String url, int bytes, String sha256});

/// The newest version on GitHub (drafts and previews don't count).
Future<Release> fetchLatestRelease() async => parseRelease(
  utf8.decode(
    await downloadBytes(
      _latestRelease,
      userAgent: 'OffBeat music player',
      maxBytes: 1 << 20,
    ),
  ),
);

/// The release in GitHub's answer, with the file for this device.
Release parseRelease(String json, {bool? windows}) {
  final release = jsonDecode(json) as Map<String, dynamic>;
  final tag = release['tag_name'] as String;
  return (
    version: tag.startsWith('v') ? tag.substring(1) : tag,
    notes: release['body'] as String? ?? '',
    file: _fileIn(
      release['assets'],
      windows ?? Platform.isWindows ? '-windows.zip' : '.apk',
    ),
  );
}

ReleaseFile? _fileIn(Object? assets, String ending) {
  if (assets is! List) return null;
  for (final asset in assets.whereType<Map<String, dynamic>>()) {
    if (asset
        case {
          'name': final String name,
          'browser_download_url': final String url,
          'size': final int bytes,
          'digest': final String digest,
        }
        when name.endsWith(ending) &&
            // It becomes a file name here.
            RegExp(r'^[\w.-]+$').hasMatch(name) &&
            url.startsWith(_downloads) &&
            bytes > 0 &&
            RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest)) {
      return (name: name, url: url, bytes: bytes, sha256: digest.substring(7));
    }
  }
  return null;
}

/// Whether version [a] ("1.10.0") comes after [b]. Anything that isn't
/// three numbers is never newer.
bool isNewer(String a, String b) {
  final left = _numbers(a), right = _numbers(b);
  if (left == null || right == null) return false;
  for (var i = 0; i < 3; i++) {
    if (left[i] != right[i]) return left[i] > right[i];
  }
  return false;
}

List<int>? _numbers(String version) {
  final match = RegExp(r'^(\d{1,6})\.(\d{1,6})\.(\d{1,6})$')
      .firstMatch(version);
  if (match == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
}

/// One line of a release's notes.
typedef NoteLine = ({String text, bool heading, bool bullet});

/// What changed, from a release's Markdown [notes]: its headings and
/// points, without the title and the Install part (the app does that).
List<NoteLine> noteLines(String notes) {
  final lines = <NoteLine>[];
  for (final raw in notes.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (RegExp(r'^#+\s*install', caseSensitive: false).hasMatch(line)) break;
    if (RegExp(r"^#+\s*what.?s new$", caseSensitive: false).hasMatch(line)) {
      continue;
    }
    final heading =
        line.startsWith('#') || (line.startsWith('**') && line.endsWith('**'));
    final bullet = RegExp(r'^[-*]\s').hasMatch(line);
    lines.add((
      text: line
          .replaceFirst(RegExp(r'^(#+|[-*])\s+'), '')
          .replaceAll(RegExp(r'\*\*|`'), ''),
      heading: heading,
      bullet: bullet,
    ));
  }
  return lines;
}
