// A backup of everything in one file, sealed with a password you choose.
//
// The file is plain JSON on the outside (so it can say when it was made),
// with the book inside sealed by AES-256-GCM. The key comes from your
// password through PBKDF2, so the file is safe to keep in Google Drive.
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'book.dart';
import 'codec.dart';

class BackupPasswordError implements Exception {
  const BackupPasswordError();
  @override
  String toString() => 'Wrong password, or the file was changed.';
}

/// What a backup file says about itself without the password.
class BackupInfo {
  BackupInfo({required this.created, this.device, this.app});
  final DateTime created;
  final String? device;
  final String? app;
}

/// What's inside, once opened.
class BackupContents {
  BackupContents(this.book, this.info);
  final NectarBook book;
  final BackupInfo info;

  int get entries => book.txns.length;
  int get accounts => book.accounts.length;
  int get projects => book.business.projects.length;
  DateTime? get lastEntry => book.txns.isEmpty
      ? null
      : book.txns.map((t) => t.date).reduce((a, b) => a.isAfter(b) ? a : b);
}

/// A backup password made into a key once, so daily backups can be sealed
/// without keeping the password itself. Opens with the password as usual.
class BackupKey {
  BackupKey(this.salt, this.key, this.rounds);
  final List<int> salt;
  final List<int> key;
  final int rounds;

  Map<String, Object?> toJson() => {
    'salt': base64Encode(salt),
    'key': base64Encode(key),
    'rounds': rounds,
  };

  static BackupKey? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return BackupKey(
        base64Decode(j['salt'] as String),
        base64Decode(j['key'] as String),
        j['rounds'] as int,
      );
    } catch (_) {
      return null;
    }
  }
}

class Backup {
  static const format = 'nectar-backup';
  static const version = 1;

  /// PBKDF2 rounds. Lower only in tests.
  static int rounds = 120000;

  static final _algo = AesGcm.with256bits();

  static Future<SecretKey> _key(String password, List<int> salt, int n) =>
      Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: n,
        bits: 256,
      ).deriveKeyFromPassword(password: password, nonce: salt);

  /// The key for [password], for [sealWith].
  static Future<BackupKey> keyFor(String password) async {
    if (password.length < 6) {
      throw ArgumentError('Use at least 6 characters for the password.');
    }
    final r = Random.secure();
    final salt = List<int>.generate(16, (_) => r.nextInt(256));
    final key = await _key(password, salt, rounds);
    return BackupKey(salt, await key.extractBytes(), rounds);
  }

  /// The file's bytes.
  static Future<List<int>> seal(
    NectarBook book,
    String password, {
    DateTime? now,
    String? device,
    String? app,
  }) async => sealWith(
    book,
    await keyFor(password),
    now: now,
    device: device,
    app: app,
  );

  /// Sealed with a key made earlier by [keyFor]; opens with its password.
  static Future<List<int>> sealWith(
    NectarBook book,
    BackupKey k, {
    DateTime? now,
    String? device,
    String? app,
  }) async {
    final salt = k.salt;
    final key = SecretKey(k.key);
    final plain = utf8.encode(jsonEncode(bookToJson(book)));
    final box = await _algo.encrypt(plain, secretKey: key);
    final created = (now ?? DateTime.now()).toUtc();
    return utf8.encode(
      const JsonEncoder.withIndent('  ').convert({
        'format': format,
        'version': version,
        'created': created.toIso8601String(),
        'device': ?device,
        'app': ?app,
        'kdf': {'name': 'pbkdf2-sha256', 'rounds': k.rounds},
        'salt': base64Encode(salt),
        'sealed': base64Encode(box.concatenation()),
      }),
    );
  }

  static Map<String, Object?> _outer(List<int> bytes) {
    try {
      final j = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      if (j['format'] != format) throw const FormatException();
      return j;
    } catch (_) {
      throw const FormatException('This isn\'t a Nectar backup file.');
    }
  }

  /// When and where the file was made. No password needed.
  static BackupInfo peek(List<int> bytes) {
    final j = _outer(bytes);
    return BackupInfo(
      created: DateTime.parse(j['created'] as String),
      device: j['device'] as String?,
      app: j['app'] as String?,
    );
  }

  /// Throws [BackupPasswordError] for a wrong password.
  static Future<BackupContents> open(List<int> bytes, String password) async {
    final j = _outer(bytes);
    if ((j['version'] as int? ?? 0) > version) {
      throw const FormatException(
        'This backup was made by a newer Nectar. Update the app first.',
      );
    }
    final kdf = j['kdf'] as Map<String, Object?>? ?? const {};
    final key = await _key(
      password,
      base64Decode(j['salt'] as String),
      kdf['rounds'] as int? ?? rounds,
    );
    final box = SecretBox.fromConcatenation(
      base64Decode(j['sealed'] as String),
      nonceLength: 12,
      macLength: 16,
    );
    final List<int> plain;
    try {
      plain = await _algo.decrypt(box, secretKey: key);
    } on SecretBoxAuthenticationError {
      throw const BackupPasswordError();
    }
    final book = bookFromJson(
      jsonDecode(utf8.decode(plain)) as Map<String, Object?>,
    );
    return BackupContents(book, peek(bytes));
  }

  /// "nectar-backup-2026-12-11-0930.nectar"
  static String fileName(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    final l = t.toLocal();
    return 'nectar-backup-${l.year}-${two(l.month)}-${two(l.day)}-'
        '${two(l.hour)}${two(l.minute)}.nectar';
  }
}
