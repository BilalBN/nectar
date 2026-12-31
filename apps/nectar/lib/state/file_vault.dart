// Moves attached files to where they belong. See nectar_core files.dart.
//
// - The Mac with a Google Drive folder set ("keeps Drive") saves every file
//   into Drive as the plain original.
// - Another device relays its own files through the sync server, compressed
//   losslessly and encrypted. The Mac collects them and deletes them from
//   the server, so the droplet holds a file only while it's in transit.
// - A device can ask for a file it doesn't have; the Mac sends it the same
//   way, and the server copy is deleted once it arrives.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:macos_secure_bookmarks/macos_secure_bookmarks.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/problem_log.dart';
import 'app_state.dart';
import 'sync_api.dart';

/// Where a file is, seen from one device.
enum FileWhere {
  /// Saved in Google Drive by the Mac. Done.
  inDrive,

  /// Waiting on the server for the Mac to save it.
  onServer,

  /// On this device; it goes to the server on the next sync.
  here,

  /// Not here, not sent: on the device it was attached on (or lost there).
  elsewhere,
}

class FileVault extends ChangeNotifier {
  // ignore: prefer_initializing_formals
  FileVault(this.app, {Directory? root, this.sandboxed}) : _root = root;

  final AppState app;
  Directory? _root;

  /// Mac App Store sandbox: the Drive folder needs a bookmark to stay
  /// reachable after a restart. Null: decide from the platform.
  final bool? sandboxed;
  bool get _sandbox => sandboxed ?? Platform.isMacOS;

  bool running = false;
  bool _again = false;
  String? lastError;

  /// Files being moved right now (ids), for spinners.
  final Set<String> busy = {};

  Future<Directory> get root async {
    if (_root == null) {
      final base = await getApplicationSupportDirectory();
      _root = Directory('${base.path}/files');
    }
    await _root!.create(recursive: true);
    return _root!;
  }

  File _localPath(Directory r, Attachment a) =>
      File('${r.path}/${a.id}${a.ext.isEmpty ? '' : '.${a.ext}'}');

  /// This device's own copy, if it has one.
  Future<File?> localFile(Attachment a) async {
    final f = _localPath(await root, a);
    return await f.exists() ? f : null;
  }

  // --------------------------------------------------------- Drive

  Map<String, Object?> get _drive =>
      (app.pref('drive') as Map?)?.cast<String, Object?>() ?? {};

  /// The Google Drive folder picked on this device ("My Drive").
  String? get drivePath => _drive['path'] as String?;
  bool get keepsDrive => drivePath != null;
  bool _entered = false;

  Future<Directory?> _driveDir() async {
    final path = drivePath;
    if (path == null) return null;
    if (_sandbox && !_entered) {
      final mark = _drive['bookmark'] as String?;
      if (mark != null) {
        try {
          final r = await SecureBookmarks().resolve(
            id: 'drive',
            bookmarkBytes: base64Decode(mark),
          );
          if (r.refreshedBookmark != null) {
            await app.setPref('drive', {
              ..._drive,
              'bookmark': base64Encode(r.refreshedBookmark!),
            });
          }
          _entered = true;
        } on MissingPluginException {
          _entered = true;
        } catch (e) {
          lastError =
              'Can\'t reach the Google Drive folder. Pick it again in '
              'Settings → Bills and files.';
          return null;
        }
      }
    }
    final dir = Directory('$path/Nectar');
    await dir.create(recursive: true);
    return dir;
  }

  /// A folder inside Nectar's Drive folder (e.g. "Backups"), made if needed.
  Future<Directory?> driveSubfolder(String name) async {
    final d = await _driveDir();
    if (d == null) return null;
    final sub = Directory('${d.path}/$name');
    await sub.create(recursive: true);
    return sub;
  }

  /// Sets this device's Google Drive folder. Nectar saves files in a
  /// "Nectar" folder inside it.
  Future<void> setDriveFolder(String path) async {
    String? mark;
    if (_sandbox) {
      try {
        final m = await SecureBookmarks().mint(Directory(path));
        mark = base64Encode(m.bookmark);
        _entered = false;
      } on MissingPluginException {
        // No bookmark service (tests): the folder is used as it is.
      }
    }
    await app.setPref('drive', {'path': path, 'bookmark': ?mark});
    notifyListeners();
    unawaited(process());
  }

  Future<void> clearDriveFolder() async {
    if (_sandbox && _entered) {
      await SecureBookmarks().release('drive');
      _entered = false;
    }
    await app.setPref('drive', null);
    notifyListeners();
  }

  Future<File?> driveFile(Attachment a) async {
    if (a.drivePath == null) return null;
    final dir = await _driveDir();
    if (dir == null) return null;
    final f = File('${dir.path}/${a.drivePath}');
    return await f.exists() ? f : null;
  }

  /// The same, without waiting (null if not known yet).
  File? openableNow(Attachment a) {
    final r = _root;
    if (r != null) {
      final f = _localPath(r, a);
      if (f.existsSync()) return f;
    }
    final path = drivePath;
    if (path != null && a.drivePath != null && (!_sandbox || _entered)) {
      final f = File('$path/Nectar/${a.drivePath}');
      if (f.existsSync()) return f;
    }
    return null;
  }

  /// The file to open on this device: its own copy, else the Drive copy.
  Future<File?> openable(Attachment a) async =>
      await localFile(a) ?? await driveFile(a);

  /// Writes the original into Drive and returns its path inside the Nectar
  /// folder. An identical file already there is reused.
  Future<String> _toDrive(Directory dir, Attachment a, List<int> bytes) async {
    final want = drivePathFor(app.book!, a);
    final dot = want.lastIndexOf('.');
    final stem = dot < 0 ? want : want.substring(0, dot);
    final ext = dot < 0 ? '' : want.substring(dot);
    for (var n = 1; n < 100; n++) {
      final rel = n == 1 ? want : '$stem ($n)$ext';
      final f = File('${dir.path}/$rel');
      if (await f.exists()) {
        if (await sha256Hex(await f.readAsBytes()) == a.sha256) return rel;
        continue;
      }
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes, flush: true);
      return rel;
    }
    throw StateError('Too many files named $want');
  }

  // ---------------------------------------------------------- adding

  /// Attaches a file to [owner] (`txn:ID`, `bdoc:ID`...). The same file
  /// on the same entry is kept once.
  Future<Attachment> add(String owner, String name, List<int> bytes) async {
    final sha = await sha256Hex(bytes);
    for (final a in app.book!.attachments) {
      if (a.owner == owner && a.sha256 == sha) return a;
    }
    final a = Attachment(
      id: newId().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), ''),
      owner: owner,
      name: name.trim().isEmpty ? 'file' : name.trim(),
      size: bytes.length,
      sha256: sha,
      added: app.clock().toUtc(),
    );
    final f = _localPath(await root, a);
    await f.writeAsBytes(bytes, flush: true);
    await app.saveFileRecord(a);
    unawaited(process());
    return a;
  }

  /// Where a file is, seen from this device.
  Future<FileWhere> where(Attachment a) async {
    if (a.inDrive) return FileWhere.inDrive;
    if (a.onServer) return FileWhere.onServer;
    if (await localFile(a) != null) return FileWhere.here;
    return FileWhere.elsewhere;
  }

  /// The original attached again, for a file whose copy was lost (Nectar
  /// reinstalled on the phone, say). It keeps its place on the entry.
  Future<Attachment> replace(Attachment a, String name, List<int> bytes) async {
    final old = await localFile(a);
    if (old != null) await old.delete();
    final b = a.copyWith(
      name: name.trim().isEmpty ? a.name : name.trim(),
      size: bytes.length,
      sha256: await sha256Hex(bytes),
      onServer: false,
      clearWanted: true,
    );
    await _localPath(await root, b).writeAsBytes(bytes, flush: true);
    await app.saveFileRecord(b);
    unawaited(() async {
      await app.syncNow();
      await process();
    }());
    return b;
  }

  /// Takes a file off its entry. The Drive copy stays (it's your record);
  /// any copy waiting on the server is deleted.
  Future<void> remove(Attachment a) async {
    final f = await localFile(a);
    if (f != null) await f.delete();
    if (a.onServer) {
      try {
        await app.fileApi?.deleteFile(a.id);
      } catch (_) {}
    }
    await app.removeFileRecord(a.id);
  }

  /// Asks the Mac to send a file this device doesn't have.
  Future<void> request(Attachment a) async {
    await app.saveFileRecord(a.copyWith(wantedBy: app.syncState!.deviceId));
    unawaited(app.syncNow());
  }

  /// Frees space: drops this device's copies of files already in Drive.
  Future<int> clearSaved() async {
    var freed = 0;
    for (final a in app.book!.attachments) {
      if (!a.inDrive) continue;
      final f = await localFile(a);
      if (f == null) continue;
      freed += await f.length();
      await f.delete();
    }
    notifyListeners();
    return freed;
  }

  // ----------------------------------------------------------- moving

  Future<void> _send(
    SyncApi api,
    BookCipher c,
    Attachment a,
    Uint8List raw,
  ) async {
    final packed = await Isolate.run(() => packLossless(raw));
    final sealed = await c.sealBytes(packed.bytes);
    await api.putFile(a.id, sealed);
    await app.saveFileRecord(
      app.book!
          .file(a.id)!
          .copyWith(
            onServer: true,
            packing: packed.packing,
            packedSize: packed.bytes.length,
          ),
    );
  }

  /// The original from the server, checked against its fingerprint; null
  /// if it isn't there.
  Future<Uint8List?> _fetch(SyncApi api, BookCipher c, Attachment a) async {
    final sealed = await api.getFile(a.id);
    if (sealed == null) return null;
    final packed = await c.openBytes(sealed);
    final bytes = await Isolate.run(() => unpackFile(packed, a.packing));
    if (await sha256Hex(bytes) != a.sha256) {
      throw StateError('${a.name} arrived damaged; it will be sent again.');
    }
    return bytes;
  }

  Completer<void>? _done;

  /// Does whatever each file needs next. Safe to call any time: a call
  /// while it's running waits for that run, which goes round once more.
  Future<void> process() {
    if (_done != null) {
      _again = true;
      return _done!.future;
    }
    final done = _done = Completer<void>();
    () async {
      try {
        do {
          _again = false;
          await _run();
        } while (_again);
      } finally {
        _done = null;
        done.complete();
      }
    }();
    return done.future;
  }

  Future<void> _run() async {
    if (app.book == null) return;
    running = true;
    lastError = null;
    notifyListeners();
    try {
      final me = app.syncState!.deviceId;
      final api = app.fileApi;
      final c = app.fileCipher;
      final drive = keepsDrive ? await _driveDir() : null;
      for (final id in [for (final a in app.book!.attachments) a.id]) {
        final a = app.book!.file(id);
        if (a == null) continue;
        busy.add(id);
        notifyListeners();
        try {
          await _step(a, me, api, c, drive);
        } on SyncError catch (e) {
          lastError = e.message;
          if (e.offline) break;
          ProblemLog.instance.note('Files', e.message);
        } catch (e, st) {
          lastError = '${a.name}: $e';
          ProblemLog.instance.note('Files', e, st);
        } finally {
          busy.remove(id);
        }
      }
    } finally {
      running = false;
      notifyListeners();
    }
  }

  Future<void> _step(
    Attachment a,
    String me,
    SyncApi? api,
    BookCipher? c,
    Directory? drive,
  ) async {
    final local = await localFile(a);
    final online = api != null && c != null;

    // 1. This Mac keeps Drive: save anything not there yet.
    if (drive != null && !a.inDrive) {
      Uint8List? bytes = await local?.readAsBytes();
      if (bytes == null && a.onServer && online) {
        bytes = await _fetch(api, c, a);
        if (bytes == null) {
          // Gone from the server (cleared after 30 days): the device
          // that has it sends it again.
          await app.saveFileRecord(a.copyWith(onServer: false));
          return;
        }
      }
      if (bytes == null) {
        // Maybe saved already, and that change was overwritten.
        final f = File('${drive.path}/${drivePathFor(app.book!, a)}');
        if (await f.exists() &&
            await sha256Hex(await f.readAsBytes()) == a.sha256) {
          await app.saveFileRecord(
            a.copyWith(drivePath: drivePathFor(app.book!, a)),
          );
        }
        return;
      }
      final rel = await _toDrive(drive, a, bytes);
      if (a.onServer && online) await api.deleteFile(a.id);
      await app.saveFileRecord(
        app.book!.file(a.id)!.copyWith(drivePath: rel, onServer: false),
      );
      return;
    }
    if (!online) return;

    // 2. Not in Drive yet: send it to the Mac through the server.
    if (!a.inDrive && !a.onServer && local != null) {
      await _send(api, c, a, await local.readAsBytes());
      return;
    }

    // 3. Another device asked for it, and this one has it.
    if (a.wantedBy != null && a.wantedBy != me && !a.onServer) {
      final f = local ?? await driveFile(a);
      if (f != null) await _send(api, c, a, await f.readAsBytes());
      return;
    }

    // 4. This device asked for it.
    if (a.wantedBy == me) {
      if (local != null) {
        await app.saveFileRecord(a.copyWith(clearWanted: true));
        return;
      }
      if (!a.onServer) return;
      final bytes = await _fetch(api, c, a);
      if (bytes == null) {
        await app.saveFileRecord(a.copyWith(onServer: false));
        return;
      }
      await _localPath(await root, a).writeAsBytes(bytes, flush: true);
      await api.deleteFile(a.id);
      await app.saveFileRecord(
        app.book!.file(a.id)!.copyWith(onServer: false, clearWanted: true),
      );
    }
  }

  /// Where a file is, in words.
  String whereIs(Attachment a, {required bool here}) {
    if (busy.contains(a.id)) return 'Moving…';
    if (a.inDrive) return here ? 'In Google Drive and here' : 'In Google Drive';
    if (a.onServer && a.wantedBy == null) return 'On its way to the Mac';
    if (a.wantedBy != null) return 'Asked the Mac for it';
    return here ? 'Only here for now' : 'On another device';
  }
}
