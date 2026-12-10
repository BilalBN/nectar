import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:nectar_core/nectar_core.dart';

/// Asks for the Personal Finance workbook and returns its bytes.
Future<List<int>?> pickSheet() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Excel workbook',
        extensions: ['xlsx'],
        uniformTypeIdentifiers: ['org.openxmlformats.spreadsheetml.sheet'],
      ),
    ],
  );
  return file?.readAsBytes();
}

/// A backup file picked from disk, not opened yet.
class PickedBackup {
  PickedBackup(this.bytes, this.name);
  final List<int> bytes;
  final String name;

  /// Backups from before 0.6 are plain JSON with no password.
  bool get sealed {
    try {
      Backup.peek(bytes);
      return true;
    } on FormatException {
      return false;
    }
  }

  NectarBook openPlain() =>
      bookFromJson(jsonDecode(utf8.decode(bytes)) as Map<String, Object?>);
}

/// Asks for a Nectar backup (.nectar, or an older .json).
Future<PickedBackup?> pickBackup() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Nectar backup',
        extensions: ['nectar', 'json'],
        uniformTypeIdentifiers: ['public.data', 'public.json'],
        mimeTypes: ['application/octet-stream', 'application/json'],
      ),
    ],
  );
  if (file == null) return null;
  return PickedBackup(await file.readAsBytes(), file.name);
}

/// Saves a sealed backup: on the Mac where you choose, on the phone
/// through the share sheet (Drive, Files, email...). Returns where it went,
/// or null if cancelled.
Future<String?> saveBackup(List<int> bytes, String name) async {
  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    final loc = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Nectar backup', extensions: ['nectar']),
      ],
    );
    if (loc == null) return null;
    await File(loc.path).writeAsBytes(bytes);
    return loc.path;
  }
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(bytes);
  final r = await SharePlus.instance.share(
    ShareParams(
      files: [XFile(f.path, mimeType: 'application/octet-stream')],
      subject: name,
    ),
  );
  return r.status == ShareResultStatus.dismissed ? null : name;
}
