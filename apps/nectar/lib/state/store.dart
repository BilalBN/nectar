import 'dart:convert';
import 'dart:io';

import 'package:nectar_core/nectar_core.dart';
import 'package:path_provider/path_provider.dart';

/// Where the book is kept. The app only talks to this interface, so tests
/// can use memory and M3 can add encrypted sync behind it.
abstract class BookStore {
  Future<NectarBook?> load();
  Future<void> save(NectarBook book);

  /// Shown in Settings so you know where your data lives.
  String get location;
}

/// Keeps the book as one JSON file in the app's private folder, with a
/// rolling daily copy so a bad save can always be undone.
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

  File get _file => File('${dir.path}/book.json');

  @override
  String get location => _file.path;

  @override
  Future<NectarBook?> load() async {
    if (!await _file.exists()) return null;
    final text = await _file.readAsString();
    return bookFromJson(jsonDecode(text) as Map<String, Object?>);
  }

  @override
  Future<void> save(NectarBook book) async {
    final text = const JsonEncoder.withIndent(' ').convert(bookToJson(book));
    // Write to a temporary file, then swap it in, so a crash mid-write
    // never leaves a half-written book.
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(_file.path);
    await _dailyCopy(text);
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
  MemoryStore([this.book]);
  NectarBook? book;
  int saves = 0;

  @override
  Future<NectarBook?> load() async => book;

  @override
  Future<void> save(NectarBook b) async {
    // Store a copy through JSON so tests catch anything that doesn't save.
    book = bookFromJson(
      jsonDecode(jsonEncode(bookToJson(b))) as Map<String, Object?>,
    );
    saves++;
  }

  @override
  String get location => 'memory';
}
