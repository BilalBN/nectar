import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'synced_book.dart';

/// Encrypts each change on the device before it leaves, with AES-256-GCM.
/// The server only ever stores the sealed text.
class BookCipher {
  BookCipher(List<int> key) : assert(key.length == 32), _key = SecretKey(key);

  final SecretKey _key;
  static final _algo = AesGcm.with256bits();

  /// A new random key, base64.
  static String newKey() {
    final r = Random.secure();
    return base64Encode(List<int>.generate(32, (_) => r.nextInt(256)));
  }

  static BookCipher fromBase64(String key) => BookCipher(base64Decode(key));

  Future<String> seal(String plain) async {
    final box = await _algo.encrypt(utf8.encode(plain), secretKey: _key);
    return base64Encode(box.concatenation());
  }

  /// A file, sealed: nonce + ciphertext + tag.
  Future<List<int>> sealBytes(List<int> plain) async =>
      (await _algo.encrypt(plain, secretKey: _key)).concatenation();

  Future<List<int>> openBytes(List<int> sealed) => _algo.decrypt(
    SecretBox.fromConcatenation(sealed, nonceLength: 12, macLength: 16),
    secretKey: _key,
  );

  /// Throws [SecretBoxAuthenticationError] if the text was changed or was
  /// sealed with another key.
  Future<String> open(String sealed) async {
    final box = SecretBox.fromConcatenation(
      base64Decode(sealed),
      nonceLength: 12,
      macLength: 16,
    );
    return utf8.decode(await _algo.decrypt(box, secretKey: _key));
  }
}

/// One sealed change as the server sees it.
class SealedOp {
  SealedOp({required this.id, required this.blob, this.seq});
  final String id;
  final String blob;
  final int? seq;
}

class PullPage {
  PullPage(this.ops, this.lastSeq, {this.more = false});
  final List<SealedOp> ops;
  final int lastSeq;
  final bool more;
}

/// How the engine reaches the server. The app uses HTTP; tests use memory.
abstract class SyncTransport {
  /// Stores the ops (ignoring any already stored, by id).
  Future<void> push(List<SealedOp> ops);
  Future<PullPage> pull(int sinceSeq);
}

class SyncReport {
  SyncReport({
    required this.pushed,
    required this.pulled,
    required this.applied,
  });
  final int pushed;
  final int pulled;

  /// Pulled changes that actually changed this device's book.
  final int applied;
}

/// Pushes waiting changes, then pulls everything new.
class SyncEngine {
  SyncEngine(this.book, this.cipher, this.transport);

  final SyncedBook book;
  final BookCipher cipher;
  final SyncTransport transport;

  Future<SyncReport> syncOnce({DateTime? now}) async {
    final s = book.sync;
    // Push in batches so a big first upload doesn't time out.
    final sending = [...s.outbox];
    var pushed = 0;
    for (var i = 0; i < sending.length; i += 200) {
      final batch = sending.skip(i).take(200).toList();
      await transport.push([
        for (final op in batch)
          SealedOp(id: op.id, blob: await cipher.seal(jsonEncode(op.toJson()))),
      ]);
      final ids = {for (final o in batch) o.id};
      s.outbox.removeWhere((o) => ids.contains(o.id));
      pushed += batch.length;
    }

    var pulled = 0, applied = 0;
    while (true) {
      final page = await transport.pull(s.lastSeq);
      final ops = <Op>[];
      for (final sealed in page.ops) {
        final op = Op.fromJson(
          jsonDecode(await cipher.open(sealed.blob)) as Map<String, Object?>,
        );
        // Our own changes come back too; they're already applied.
        if (op.hlc.device != s.deviceId) ops.add(op);
      }
      applied += book.applyRemote(ops);
      pulled += page.ops.length;
      s.lastSeq = page.lastSeq;
      if (!page.more) break;
    }
    s.lastSyncedAt = now ?? DateTime.now();
    return SyncReport(pushed: pushed, pulled: pulled, applied: applied);
  }
}

/// What the phone needs to join: the server, a one-time invite, and the
/// book key. Shown as a QR code or text on the Mac; never sent to the server.
class JoinCode {
  JoinCode({required this.server, required this.invite, required this.bookKey});

  final String server;
  final String invite;
  final String bookKey;

  static const _prefix = 'nectar1:';

  @override
  String toString() =>
      _prefix +
      base64Url
          .encode(
            utf8.encode(jsonEncode({'s': server, 'i': invite, 'k': bookKey})),
          )
          .replaceAll('=', '');

  static JoinCode parse(String text) {
    var t = text.trim().replaceAll(RegExp(r'\s'), '');
    if (!t.startsWith(_prefix)) {
      throw const FormatException('That isn’t a Nectar join code.');
    }
    t = t.substring(_prefix.length);
    t = t.padRight((t.length + 3) ~/ 4 * 4, '=');
    try {
      final j =
          jsonDecode(utf8.decode(base64Url.decode(t))) as Map<String, Object?>;
      return JoinCode(
        server: j['s'] as String,
        invite: j['i'] as String,
        bookKey: j['k'] as String,
      );
    } catch (_) {
      throw const FormatException(
        'The join code is incomplete. Copy it again.',
      );
    }
  }
}

/// The recovery key shown to save in a password manager: the book key in
/// groups of four for easier copying.
String recoveryKeyText(String bookKey) {
  final hex = base64Decode(bookKey)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
  return [for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4)]
      .join('-');
}

/// Reads a recovery key back into a book key.
String bookKeyFromRecovery(String text) {
  final hex = text.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
  if (hex.length != 64) {
    throw const FormatException('A recovery key has 64 letters and digits.');
  }
  return base64Encode([
    for (var i = 0; i < 64; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}
