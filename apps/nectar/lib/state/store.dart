import 'dart:convert';
import 'dart:io';

import 'package:nectar_core/nectar_core.dart';
import 'package:path_provider/path_provider.dart';

/// What a device keeps: the book and its sync bookkeeping.
class Saved {
  Saved(this.book, this.sync);
  final NectarBook book;
  final SyncState? sync;
}

/// Where the book is kept. The app only talks to this interface, so tests
/// can use memory.
abstract class BookStore {
  Future<Saved?> load();
  Future<void> save(NectarBook book, SyncState sync);

  /// Shown in Settings so you know where your data lives.
  String get location;

  /// This device's own settings (voice language, app lock); not synced.
  Future<Map<String, Object?>> loadPrefs();
  Future<void> savePrefs(Map<String, Object?> prefs);
}

/// Keeps the book as JSON in the app's private folder, with a rolling daily
/// copy so a bad save can always be undone. Sync bookkeeping (including
/// the device's sign-in and encryption key) sits beside it in sync.json.
class FileStore implements BookStore {
  FileStore._(this.dir);

  static Future<FileStore> open({Directory? at}) async {
    final base = at ?? await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/data');
    await dir.create(recursive: true);
    return FileStore._(dir);
  }

  final Directory dir;
  static const keepDailyCopies = 30;

  File get _book => File('${dir.path}/book.json');
  File get _sync => File('${dir.path}/sync.json');
  File get _prefs => File('${dir.path}/prefs.json');

  @override
  Future<Map<String, Object?>> loadPrefs() async {
    if (!await _prefs.exists()) return {};
    try {
      return jsonDecode(await _prefs.readAsString()) as Map<String, Object?>;
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> savePrefs(Map<String, Object?> prefs) =>
      _write(_prefs, jsonEncode(prefs));

  @override
  String get location => _book.path;

  @override
  Future<Saved?> load() async {
    if (!await _book.exists()) return null;
    final book = bookFromJson(
      jsonDecode(await _book.readAsString()) as Map<String, Object?>,
    );
    SyncState? sync;
    if (await _sync.exists()) {
      sync = SyncState.fromJson(
        jsonDecode(await _sync.readAsString()) as Map<String, Object?>,
      );
    }
    return Saved(book, sync);
  }

  @override
  Future<void> save(NectarBook book, SyncState sync) async {
    final text = const JsonEncoder.withIndent(' ').convert(bookToJson(book));
    await _write(_book, text);
    await _write(_sync, jsonEncode(sync.toJson()));
    await _dailyCopy(text);
  }

  /// Write to a temporary file, then swap it in, so a crash mid-write
  /// never leaves a half-written file.
  Future<void> _write(File f, String text) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(f.path);
  }

  Future<void> _dailyCopy(String text) async {
    final backups = Directory('${dir.path}/backups');
    await backups.create(recursive: true);
    final now = DateTime.now();
    final stamp = '${now.year}-${_two(now.month)}-${_two(now.day)}';
    await File('${backups.path}/book-$stamp.json').writeAsString(text);
    final copies =
        backups
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    for (final old in copies.skip(keepDailyCopies)) {
      await old.delete();
    }
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}

/// Keeps everything in memory. Used by tests.
class MemoryStore implements BookStore {
  MemoryStore([this.book, this.sync]);
  NectarBook? book;
  SyncState? sync;
  int saves = 0;

  @override
  Future<Saved?> load() async => book == null ? null : Saved(book!, sync);

  @override
  Future<void> save(NectarBook b, SyncState s) async {
    // Store copies through JSON so tests catch anything that doesn't save.
    book = bookFromJson(
      jsonDecode(jsonEncode(bookToJson(b))) as Map<String, Object?>,
    );
    sync = SyncState.fromJson(
      jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>,
    );
    saves++;
  }

  @override
  String get location => 'memory';

  /// Tests start unlocked; a real device locks by default.
  Map<String, Object?> prefs = {'lock': false};

  @override
  Future<Map<String, Object?>> loadPrefs() async => {...prefs};

  @override
  Future<void> savePrefs(Map<String, Object?> p) async => prefs = {...p};
}
