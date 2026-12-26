import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// Another OffBeat this one is paired with.
@immutable
class Paired {
  const Paired({
    required this.id,
    required this.name,
    required this.secret,
    required this.since,
  });

  Paired.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      secret = json['secret'] as String,
      since = DateTime.fromMillisecondsSinceEpoch(json['since'] as int);

  /// On the phone: the SHA-256 of the laptop's certificate, which no other
  /// device can show. On the laptop: the id the phone made for itself.
  final String id;
  final String name;

  /// On the phone: what it proves itself with. On the laptop: only the
  /// SHA-256 of that, so its file is of no use to anyone else.
  final String secret;
  final DateTime since;

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'secret': secret,
    'since': since.millisecondsSinceEpoch,
  };
}

/// What this device remembers of pairing: its own id and the others. In a
/// file of its own, not the settings: those go into backups.
class PairingStore {
  PairingStore(this.file);

  final File file;

  Future<({String me, List<Paired> others})> load() async {
    try {
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return (
        me: json['me'] as String,
        others: [
          for (final item in json['others'] as List)
            Paired.fromJson(item as Map<String, dynamic>),
        ],
      );
    } catch (_) {
      // Not there yet, or broken: paired with none.
      return (me: newSecret(16), others: const <Paired>[]);
    }
  }

  Future<void> save(String me, List<Paired> others) => _write(file, {
    'me': me,
    'others': [for (final other in others) other.toJson()],
  });
}

/// Written beside it first, so a crash leaves the old file or the new.
Future<void> _write(File file, Object json) async {
  await file.parent.create(recursive: true);
  final part = File('${file.path}.part');
  await part.writeAsString(jsonEncode(json), flush: true);
  await part.rename(file.path);
}

/// Random bytes from the system, in hex.
String newSecret([int bytes = 32]) {
  final random = Random.secure();
  return [
    for (var i = 0; i < bytes; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// The SHA-256 of [text], in hex.
String hashOf(String text) => sha256.convert(utf8.encode(text)).toString();

/// What tells a certificate apart: the SHA-256 of all of it.
String certificateId(List<int> der) => sha256.convert(der).toString();

/// The six digits both screens show while pairing. They come from the
/// laptop's certificate as each side sees it and a random number from each
/// side, so a device in between (which can only show its own certificate)
/// gives the two screens different digits, but for one try in a million:
/// the laptop is bound to its number ([hashOf] of it is sent first) before
/// it sees the phone's.
String pairingNumber({
  required String certificate,
  required String phone,
  required String phoneNonce,
  required String laptopNonce,
}) {
  final sum = sha256
      .convert(utf8.encode('$certificate|$phone|$phoneNonce|$laptopNonce'))
      .bytes;
  var number = 0;
  for (final byte in sum.take(6)) {
    number = number * 256 + byte;
  }
  return (number % 1000000).toString().padLeft(6, '0');
}

/// The laptop's certificate and key, made once by Windows and kept in
/// [file]; the phone knows the laptop by it.
class SyncIdentity {
  SyncIdentity._(this._pfx, List<int> der) : id = certificateId(der);

  final Uint8List _pfx;
  final String id;

  /// Only keeps the format's rules: the file itself is the secret.
  static const _password = 'offbeat';

  late final SecurityContext context = SecurityContext()
    ..useCertificateChainBytes(_pfx, password: _password)
    ..usePrivateKeyBytes(_pfx, password: _password);

  static Future<SyncIdentity> loadOrMake(File file) async {
    try {
      return _read(jsonDecode(await file.readAsString()) as Map);
    } catch (_) {
      // Not made yet, or broken: a new one (and pairing again).
    }
    final made = await _make();
    final identity = _read(made);
    await _write(file, made);
    return identity;
  }

  static SyncIdentity _read(Map<dynamic, dynamic> json) {
    final identity = SyncIdentity._(
      base64Decode(json['pfx'] as String),
      base64Decode(json['certificate'] as String),
    );
    identity.context; // Throws now rather than at the first phone.
    return identity;
  }

  /// In memory only: nothing goes into Windows' certificate store.
  static const _script = r'''
$ErrorActionPreference = 'Stop'
$key = New-Object System.Security.Cryptography.RSACng 2048
$request = New-Object System.Security.Cryptography.X509Certificates.CertificateRequest('CN=OffBeat', $key, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
$certificate = $request.CreateSelfSigned([DateTimeOffset]::Now.AddDays(-2), [DateTimeOffset]::Now.AddYears(50))
[Convert]::ToBase64String($certificate.Export('Pfx', 'offbeat'))
[Convert]::ToBase64String($certificate.RawData)
''';

  static Future<Map<String, String>> _make() async {
    // Encoded, so nothing in it needs quoting.
    final encoded = base64Encode([
      for (final unit in _script.codeUnits) ...[unit & 0xff, unit >> 8],
    ]);
    final result = await Process.run(
      '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}'
      r'\System32\WindowsPowerShell\v1.0\powershell.exe',
      ['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded],
    ).timeout(const Duration(seconds: 30));
    final lines = LineSplitter.split(result.stdout as String)
        .where((line) => line.trim().isNotEmpty)
        .toList();
    if (result.exitCode != 0 || lines.length != 2) {
      throw ProcessException(
        'powershell',
        const [],
        'Making the certificate: ${result.stderr}',
        result.exitCode,
      );
    }
    return {'pfx': lines[0].trim(), 'certificate': lines[1].trim()};
  }
}
