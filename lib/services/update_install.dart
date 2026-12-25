import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/utils/friendly_error.dart';
import '../core/utils/problem_log.dart';
import 'updater.dart';
import 'windows_curl.dart';

/// Something about updating the user should know, in our own words.
class UpdateException implements Exception, UserFacingError, DetailedError {
  const UpdateException(this.message, {this.details});

  @override
  final String message;
  @override
  final String? details;

  @override
  String toString() => details == null ? message : '$message $details';
}

/// Thrown out of a download the user stopped.
class UpdateCancelled implements Exception {
  const UpdateCancelled();
}

/// Stops a download that runs with it.
class CancelToken {
  bool cancelled = false;
}

/// Downloads new versions into [folder] and puts them in place.
class UpdateInstaller {
  UpdateInstaller(this.folder, {this.idle = const Duration(seconds: 30)});

  /// Holds only update files; emptied for each new download.
  final String folder;

  /// How long nothing may arrive before the download counts as broken.
  final Duration idle;

  static const _channel = MethodChannel('offbeat/install');

  String _pathOf(ReleaseFile file) => p.join(folder, file.name);

  /// Gets [file], checked against its SHA-256: only a whole, untouched
  /// download gets its name. One that is already here is used again.
  Future<String> download(
    ReleaseFile file, {
    void Function(double progress)? progress,
    CancelToken? cancel,
  }) async {
    final path = _pathOf(file);
    if (await File(path).exists() && await _sum(path) == file.sha256) {
      return path;
    }
    final dir = Directory(folder);
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);

    final part = File('$path.part');
    void got(int bytes) => progress?.call((bytes / file.bytes).clamp(0.0, 1.0));
    try {
      try {
        await _get(file, part, got, cancel);
      } catch (error) {
        if (!curlCanHelp(error)) rethrow;
        await curlToFile(file.url, part.path, got: got, maxBytes: file.bytes);
      }
      if (cancel?.cancelled ?? false) throw const UpdateCancelled();
      if (await _sum(part.path) != file.sha256) {
        throw const UpdateException(
          "The download didn't match its published checksum, so it wasn't "
          'kept. Try again.',
        );
      }
      await part.rename(path);
      return path;
    } catch (_) {
      if (await part.exists()) await part.delete();
      rethrow;
    }
  }

  static Future<String> _sum(String path) async =>
      (await sha256.bind(File(path).openRead()).first).toString();

  Future<void> _get(
    ReleaseFile file,
    File part,
    void Function(int bytes) got,
    CancelToken? cancel,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    final sink = part.openWrite();
    try {
      final request = await client.getUrl(Uri.parse(file.url));
      request.headers.set('User-Agent', 'OffBeat music player');
      final response = await request.close().timeout(idle);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      var bytes = 0;
      await sink.addStream(
        response.timeout(idle).map((chunk) {
          if (cancel?.cancelled ?? false) throw const UpdateCancelled();
          bytes += chunk.length;
          if (bytes > file.bytes) {
            throw const HttpException('More bytes than the release says');
          }
          got(bytes);
          return chunk;
        }),
      );
      if (bytes < file.bytes) throw const HttpException('Connection closed');
    } finally {
      await sink.close().catchError((_) {});
      client.close(force: true);
    }
  }

  /// Puts the downloaded [file] in place. On Windows this only gets
  /// everything ready: the app must quit right after, and a script swaps
  /// the files and opens it again. On Android the system asks, and ends
  /// the app itself; false when the user said no there.
  Future<bool> install(ReleaseFile file) async {
    final path = _pathOf(file);
    if (!await File(path).exists() || await _sum(path) != file.sha256) {
      throw const UpdateException('The download is gone. Get it again.');
    }
    if (Platform.isWindows) {
      await prepareWindows(path, p.dirname(Platform.resolvedExecutable), pid);
      return true;
    }
    try {
      return await _channel.invokeMethod<bool>('install', {'path': path}) ??
          false;
    } on PlatformException catch (error) {
      throw UpdateException(
        error.code == 'denied'
            ? 'Allow OffBeat to install apps, then try again.'
            : "Android couldn't install it.",
        details: error.message,
      );
    }
  }

  /// Unpacks [zip] and starts the script that swaps [appFolder]'s files
  /// once process [appPid] has ended.
  Future<void> prepareWindows(String zip, String appFolder, int appPid) async {
    await _checkWritable(appFolder);
    final fresh = Directory(p.join(folder, 'new'));
    if (await fresh.exists()) await fresh.delete(recursive: true);
    await fresh.create();
    final system = p.join(
      Platform.environment['SystemRoot'] ?? r'C:\Windows',
      'System32',
    );
    // Windows' own tar opens zip files.
    final unzip = await Process.run(p.join(system, 'tar.exe'), [
      '-xf',
      zip,
      '-C',
      fresh.path,
    ]);
    final whole = [
      'OffBeat.exe',
      'flutter_windows.dll',
      p.join('data', 'app.so'),
    ].every((name) => File(p.join(fresh.path, name)).existsSync());
    if (unzip.exitCode != 0 || !whole) {
      throw UpdateException(
        "The new version couldn't be unpacked.",
        details: 'tar exit ${unzip.exitCode}, whole: $whole\n${unzip.stderr}',
      );
    }

    final script = File(p.join(folder, 'update.ps1'));
    await script.writeAsString(updateScript);
    final started = File(p.join(folder, 'started'));
    for (final name in ['started', 'result']) {
      final file = File(p.join(folder, name));
      if (await file.exists()) await file.delete();
    }
    // Not detached: PowerShell ends at once without a console. It lives on
    // after the app either way.
    await Process.start(
      p.join(system, 'WindowsPowerShell', 'v1.0', 'powershell.exe'),
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        script.path,
        '-AppId',
        '$appPid',
        '-From',
        fresh.path,
        '-To',
        appFolder,
        '-Work',
        folder,
      ],
      workingDirectory: folder,
    );
    // The app may only close once the script runs, or nothing would open
    // it again (some work computers don't allow scripts).
    for (var i = 0; i < 150; i++) {
      if (await started.exists()) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw const UpdateException("Windows didn't let the update start.");
  }

  static Future<void> _checkWritable(String appFolder) async {
    final probe = File(p.join(appFolder, '.offbeat-update'));
    try {
      await probe.writeAsString('');
      await probe.delete();
    } on FileSystemException catch (error) {
      throw UpdateException(
        "OffBeat can't change its own folder. Download the new version from "
        'its page instead.',
        details: '$error',
      );
    }
  }

  /// How the last install on Windows went, told once: null when there was
  /// none, '' when it worked, else what went wrong.
  Future<String?> takeResult() async {
    final file = File(p.join(folder, 'result'));
    try {
      if (!await file.exists()) return null;
      final result = (await file.readAsString()).trim();
      await file.delete();
      return result == 'ok' ? '' : result;
    } on FileSystemException {
      return null;
    }
  }

  /// Deletes what is left of old downloads.
  Future<void> clear() async {
    try {
      final dir = Directory(folder);
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // In use; the next download empties it.
    }
  }
}

/// Runs after OffBeat has quit: moves each old file aside, puts the new one
/// there, opens OffBeat. When anything fails, or the new version ends with
/// an error within seconds, the old files go back.
const updateScript = r'''
param([int]$AppId, [string]$From, [string]$To, [string]$Work)
$ErrorActionPreference = 'Stop'
$exe = Join-Path $To 'OffBeat.exe'
$old = Join-Path $Work 'old'
$moved = New-Object System.Collections.ArrayList
$added = New-Object System.Collections.ArrayList

function Set-Result([string]$text) {
  [IO.File]::WriteAllText((Join-Path $Work 'result'), $text)
}
# A virus scanner may hold a file for a moment.
function Invoke-Patiently([scriptblock]$action) {
  for ($try = 1; ; $try++) {
    try { & $action; return } catch {
      if ($try -ge 40) { throw }
      Start-Sleep -Milliseconds 250
    }
  }
}
function New-Parent([string]$path) {
  [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
}
function Restore-Old {
  foreach ($name in $added) {
    $target = Join-Path $To $name
    Invoke-Patiently { if ([IO.File]::Exists($target)) { [IO.File]::Delete($target) } }
  }
  foreach ($name in $moved) {
    $target = Join-Path $To $name
    Invoke-Patiently { [IO.File]::Move((Join-Path $old $name), $target) }
  }
}
function Start-App {
  # Not Start-Process: it takes [ ] in a folder's name for wildcards.
  $start = New-Object Diagnostics.ProcessStartInfo $exe
  $start.WorkingDirectory = $To
  $start.UseShellExecute = $false
  [Diagnostics.Process]::Start($start)
}

[IO.File]::WriteAllText((Join-Path $Work 'started'), '')
try {
  $app = Get-Process -Id $AppId -ErrorAction SilentlyContinue
  if ($app -and -not $app.WaitForExit(60000)) { throw 'OffBeat did not close.' }
  if ([IO.Directory]::Exists($old)) { [IO.Directory]::Delete($old, $true) }
  $root = (Get-Item -LiteralPath $From).FullName.TrimEnd('\')
  foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Force) {
    $name = $file.FullName.Substring($root.Length + 1)
    $target = Join-Path $To $name
    if ([IO.File]::Exists($target)) {
      $aside = Join-Path $old $name
      New-Parent $aside
      Invoke-Patiently { [IO.File]::Move($target, $aside) }
      [void]$moved.Add($name)
    } else {
      New-Parent $target
    }
    [void]$added.Add($name)
    Invoke-Patiently { [IO.File]::Copy($file.FullName, $target, $true) }
  }
  Set-Result 'ok'
  $app = Start-App
  if ($app.WaitForExit(15000) -and $app.ExitCode -ne 0) {
    throw "The new version stopped with code $($app.ExitCode)."
  }
  foreach ($folder in @($old, $root)) {
    try { [IO.Directory]::Delete($folder, $true) } catch { }
  }
  foreach ($zip in [IO.Directory]::GetFiles($Work, '*.zip')) {
    try { [IO.File]::Delete($zip) } catch { }
  }
} catch {
  $problem = "$_"
  try { Restore-Old } catch { $problem = "$problem Restoring: $_" }
  Set-Result $problem
  $null = Start-App
}
''';
