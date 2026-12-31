// Finding a bill's link in Google Drive, for the sheet's Bill column. Uses
// the same key as Google Sheets, read-only, and sees only the "Nectar"
// folder you share with the key's email.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'google_sheets.dart';

const _files = 'https://www.googleapis.com/drive/v3/files';
const _folder = 'application/vnd.google-apps.folder';

class DriveError implements Exception {
  DriveError(this.message);
  final String message;
  @override
  String toString() => message;
}

class GoogleDriveLinks {
  GoogleDriveLinks(this.auth);
  final GoogleSheetsAuth auth;

  /// Folder path inside Nectar ("" is Nectar itself) -> Drive id.
  final _ids = <String, String>{};

  /// The link to open a file, by its path inside the Nectar folder
  /// ("Personal/2026-12/bill.jpg"). Null when Drive doesn't have it (yet).
  Future<String?> linkFor(String path) async {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    var parent = await _root();
    for (var i = 0; i < parts.length - 1; i++) {
      final at = parts.take(i + 1).join('/');
      final known = _ids[at];
      if (known != null) {
        parent = known;
        continue;
      }
      final f = await _child(parent, parts[i], folder: true);
      if (f == null) return null;
      parent = _ids[at] = f['id'] as String;
    }
    final file = await _child(parent, parts.last, folder: false);
    return file?['webViewLink'] as String?;
  }

  Future<String> _root() async {
    final known = _ids[''];
    if (known != null) return known;
    final found = await _list(
      "name = 'Nectar' and mimeType = '$_folder' and trashed = false",
    );
    if (found.isEmpty) {
      throw DriveError(
        'Nectar can\'t see your "Nectar" Drive folder. Share it with the '
        'key\'s email as Viewer.',
      );
    }
    return _ids[''] = found.first['id'] as String;
  }

  Future<Map<String, Object?>?> _child(
    String parent,
    String name, {
    required bool folder,
  }) async {
    final n = name.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
    final found = await _list(
      "name = '$n' and '$parent' in parents and trashed = false and "
      "mimeType ${folder ? '=' : '!='} '$_folder'",
    );
    return found.firstOrNull;
  }

  Future<List<Map<String, Object?>>> _list(String q) async {
    final c = await auth.client();
    final uri = Uri.parse(_files).replace(
      queryParameters: {
        'q': q,
        'fields': 'files(id,name,webViewLink)',
        'pageSize': '10',
        'supportsAllDrives': 'true',
        'includeItemsFromAllDrives': 'true',
      },
    );
    final http.Response r;
    try {
      r = await c.get(uri).timeout(GoogleSheets.callTimeout);
    } on TimeoutException {
      throw DriveError('Google Drive didn\'t answer in time.');
    } on http.ClientException catch (e) {
      throw DriveError('Couldn\'t reach Google Drive (${e.message}).');
    }
    if (r.statusCode >= 300) {
      var msg = r.body;
      try {
        msg =
            ((jsonDecode(r.body) as Map)['error'] as Map)['message'] as String;
      } catch (_) {}
      if (msg.contains('has not been used') || msg.contains('disabled')) {
        throw DriveError(
          'Turn on the Google Drive API for the key\'s Google Cloud project.',
        );
      }
      throw DriveError('Google Drive: $msg');
    }
    final files = (jsonDecode(r.body) as Map)['files'] as List? ?? const [];
    return [for (final f in files) (f as Map).cast<String, Object?>()];
  }
}
