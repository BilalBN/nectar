import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:path_provider/path_provider.dart';

import 'statement_file.dart';

/// Passwords for locked statement PDFs, one per account (a bank's password
/// is the same every month). Kept on this device only: never in the book,
/// Google Sheets, backups or the server.
///
/// Android: the phone's Keystore. Mac: a file in Nectar's private app
/// folder, which only your Mac user account can open (the Keychain would
/// ask for permission after every update, since builds aren't signed with
/// an Apple developer account).
class StatementPasswords {
  StatementPasswords._();
  static final instance = StatementPasswords._();

  /// Tests: kept in memory instead.
  @visibleForTesting
  static Map<String, String>? memoryForTests;

  static const _key = 'statementPasswords';
  static const _secure = FlutterSecureStorage();

  /// Account id → password.
  Future<Map<String, String>> all() async {
    final raw = await _read();
    if (raw == null || raw.isEmpty) return {};
    try {
      return (jsonDecode(raw) as Map).map(
        (k, v) => MapEntry(k as String, v as String),
      );
    } on FormatException {
      return {};
    }
  }

  Future<void> save(String accountId, String password) async {
    final m = await all();
    m[accountId] = password;
    await _write(jsonEncode(m));
  }

  Future<void> remove(String accountId) async {
    final m = await all();
    if (m.remove(accountId) != null) await _write(jsonEncode(m));
  }

  Future<String?> _read() async {
    if (memoryForTests != null) return jsonEncode(memoryForTests);
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        return await _secure.read(key: _key);
      }
      final f = await _file();
      return f.existsSync() ? await f.readAsString() : null;
    } on Exception {
      return null;
    }
  }

  Future<void> _write(String value) async {
    if (memoryForTests != null) {
      memoryForTests = (jsonDecode(value) as Map).map(
        (k, v) => MapEntry(k as String, v as String),
      );
      return;
    }
    if (Platform.isAndroid || Platform.isIOS) {
      await _secure.write(key: _key, value: value);
      return;
    }
    final f = await _file();
    await f.parent.create(recursive: true);
    await f.writeAsString(value, flush: true);
  }

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/statement-passwords.json');
  }
}

/// A statement opened, and how: with which account's saved password, or a
/// password you typed (and whether to remember it).
class OpenedStatement {
  OpenedStatement(
    this.source, {
    this.passwordOf,
    this.typed,
    this.remember = false,
  });
  final StatementSource source;

  /// The account whose saved password opened it.
  final String? passwordOf;
  final String? typed;
  final bool remember;
}

/// Opens a statement, trying the saved passwords first ([account]'s before
/// the others). Only if none opens it is [ask] called (null: don't ask).
/// Throws [WrongPassword] when it stays locked.
Future<OpenedStatement> openWithSavedPasswords(
  String name,
  Uint8List bytes, {
  Account? account,
  Future<(String, bool)?> Function(bool retry)? ask,
}) async {
  final saved = await StatementPasswords.instance.all();
  final order = [
    if (account != null && saved.containsKey(account.id)) account.id,
    for (final k in saved.keys)
      if (k != account?.id) k,
  ];
  var next = 0;
  var asked = 0;
  String? from;
  String? typed;
  var remember = false;
  final src = await openStatement(
    name,
    bytes,
    askPassword: (_) async {
      if (next < order.length) {
        from = order[next++];
        return saved[from];
      }
      from = null;
      if (ask == null) return null;
      final r = await ask(asked++ > 0);
      if (r == null) return null;
      typed = r.$1;
      remember = r.$2;
      return r.$1;
    },
  );
  return OpenedStatement(
    src,
    passwordOf: typed == null ? from : null,
    typed: typed,
    remember: remember,
  );
}
