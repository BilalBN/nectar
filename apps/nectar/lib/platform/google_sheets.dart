import 'dart:async';
import 'dart:io';
// Talking to Google Sheets with a service account: a Google identity that
// belongs to you, which can edit only the sheets you share with it.
import 'dart:convert';

import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:nectar_core/nectar_core.dart';

const _scope = 'https://www.googleapis.com/auth/spreadsheets';

/// Read-only Drive: to find the bills' links for the sheet's Bill column.
/// It sees only folders you share with the key's email.
const _driveScope = 'https://www.googleapis.com/auth/drive.readonly';
const _base = 'https://sheets.googleapis.com/v4/spreadsheets';

/// The email to share sheets with, from a key file. Null if it isn't one.
String? serviceAccountEmail(String keyJson) {
  try {
    final j = jsonDecode(keyJson) as Map<String, Object?>;
    if (j['type'] != 'service_account') return null;
    return j['client_email'] as String?;
  } catch (_) {
    return null;
  }
}

/// The spreadsheet id in a link, or the id itself.
String? sheetIdFrom(String text) {
  final t = text.trim();
  final m = RegExp(r'/spreadsheets/d/([A-Za-z0-9_-]{20,})').firstMatch(t);
  if (m != null) return m[1];
  if (RegExp(r'^[A-Za-z0-9_-]{30,}$').hasMatch(t)) return t;
  return null;
}

class SheetsError implements Exception {
  SheetsError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Signs in once with the key; the client refreshes its own tokens.
class GoogleSheetsAuth {
  GoogleSheetsAuth(this.keyJson);

  /// Tests: a ready client instead of signing in with a key.
  GoogleSheetsAuth.withClient(http.Client c) : keyJson = '', _given = c;

  final String keyJson;
  http.Client? _given;
  AutoRefreshingAuthClient? _client;

  Future<http.Client> client() async {
    if (_given != null) return _given!;
    try {
      return _client ??= await clientViaServiceAccount(
        ServiceAccountCredentials.fromJson(keyJson),
        const [_scope, _driveScope],
      ).timeout(GoogleSheets.callTimeout);
    } on TimeoutException {
      throw SheetsError(
        'Google didn\'t answer the sign-in. Nectar tries again in a few '
        'minutes.',
      );
    } catch (e) {
      throw SheetsError('Google didn\'t accept the key: $e');
    }
  }

  /// Drops the connection, so the next call starts a fresh one (after a
  /// call hangs, e.g. when the Mac slept or changed Wi-Fi mid-request).
  void close() {
    _client?.close();
    _client = null;
  }
}

class GoogleSheets implements SheetsService {
  GoogleSheets(this.auth, this.spreadsheetId);
  final GoogleSheetsAuth auth;
  final String spreadsheetId;

  /// Tab name -> sheet id, from the last read.
  final Map<String, int> _ids = {};

  /// How long one call to Google may take before it's given up. Without
  /// this, a connection that silently died (the Mac slept, Wi-Fi changed)
  /// waits forever and Sync stays "loading".
  static Duration callTimeout = const Duration(seconds: 90);

  Future<Map<String, Object?>> _call(
    String method,
    String path, {
    Map<String, Object?>? body,
    Map<String, Object?>? query,
  }) async {
    final c = await auth.client();
    final uri = Uri.parse('$_base/$spreadsheetId$path').replace(
      queryParameters: query?.map(
        (k, v) => MapEntry(k, v is List ? v.cast<String>() : '$v'),
      ),
    );
    final http.Response r;
    try {
      r =
          await (method == 'GET'
                  ? c.get(uri)
                  : c.post(
                      uri,
                      headers: {'content-type': 'application/json'},
                      body: jsonEncode(body ?? const {}),
                    ))
              .timeout(callTimeout);
    } on TimeoutException {
      auth.close();
      throw SheetsError(
        'Google Sheets didn\'t answer in time. Nectar tries again in a few '
        'minutes, or press Sync now.',
      );
    } on SocketException {
      auth.close();
      throw SheetsError('No internet. Nectar tries again in a few minutes.');
    } on http.ClientException catch (e) {
      auth.close();
      throw SheetsError('Couldn\'t reach Google Sheets (${e.message}).');
    }
    if (r.statusCode == 403 || r.statusCode == 404) {
      throw SheetsError(
        'Google says the sheet ${r.statusCode == 404 ? 'doesn\'t exist' : 'isn\'t shared with Nectar'}. '
        'Share it with the key\'s email as Editor.',
      );
    }
    if (r.statusCode >= 300) {
      var msg = r.body;
      try {
        msg =
            ((jsonDecode(r.body) as Map)['error'] as Map)['message'] as String;
      } catch (_) {}
      throw SheetsError('Google Sheets: $msg');
    }
    return r.body.isEmpty
        ? const {}
        : jsonDecode(r.body) as Map<String, Object?>;
  }

  /// The spreadsheet's title and its tabs.
  Future<(String, List<String>)> describe() async {
    final j = await _call(
      'GET',
      '',
      query: {'fields': 'properties.title,sheets.properties.title'},
    );
    final title = (j['properties'] as Map?)?['title'] as String? ?? '';
    final tabs = [
      for (final s in (j['sheets'] as List? ?? const []))
        ((s as Map)['properties'] as Map)['title'] as String,
    ];
    return (title, tabs);
  }

  @override
  Future<Map<String, TabSnapshot>> read(List<String> tabs) async {
    final meta = await _call(
      'GET',
      '',
      query: {
        'fields': 'sheets.properties(sheetId,title,gridProperties(rowCount,columnCount))',
      },
    );
    final grid = <String, (int, int, int)>{};
    for (final s in (meta['sheets'] as List? ?? const [])) {
      final p = (s as Map)['properties'] as Map;
      final g = p['gridProperties'] as Map? ?? const {};
      final title = p['title'] as String;
      _ids[title] = p['sheetId'] as int;
      grid[title] = (
        p['sheetId'] as int,
        g['rowCount'] as int? ?? 1000,
        g['columnCount'] as int? ?? 26,
      );
    }
    final want = [
      for (final t in tabs)
        if (grid.containsKey(t)) t,
    ];
    if (want.isEmpty) return const {};
    final j = await _call(
      'GET',
      '/values:batchGet',
      query: {
        'ranges': [for (final t in want) "'$t'"],
        'valueRenderOption': 'FORMULA',
        'dateTimeRenderOption': 'SERIAL_NUMBER',
        'majorDimension': 'ROWS',
      },
    );
    final out = <String, TabSnapshot>{};
    final ranges = j['valueRanges'] as List? ?? const [];
    for (var i = 0; i < want.length && i < ranges.length; i++) {
      final rows = ((ranges[i] as Map)['values'] as List? ?? const [])
          .map((r) => [...(r as List)])
          .toList();
      final (id, rowCount, colCount) = grid[want[i]]!;
      out[want[i]] = TabSnapshot(
        want[i],
        rows,
        sheetId: id,
        rowCount: rowCount,
        colCount: colCount,
      );
    }
    return out;
  }

  Map<String, Object?> _range(String tab, int r0, int r1, int c0, int c1) => {
    'sheetId': _ids[tab],
    'startRowIndex': r0,
    'endRowIndex': r1,
    'startColumnIndex': c0,
    'endColumnIndex': c1,
  };

  @override
  Future<void> apply(List<SheetOp> ops) async {
    if (ops.isEmpty) return;
    final requests = <Map<String, Object?>>[];
    final values = <Map<String, Object?>>[];
    for (final op in ops) {
      final id = _ids[op.tab];
      switch (op) {
        case SetCells():
          values.add({
            'range': op.a1,
            'values': [op.values],
          });
        case InsertRows():
          requests.add({
            'insertDimension': {
              'range': {
                'sheetId': id,
                'dimension': 'ROWS',
                'startIndex': op.at,
                'endIndex': op.at + op.count,
              },
              'inheritFromBefore': true,
            },
          });
        case GrowRows():
          requests.add({
            'appendDimension': {
              'sheetId': id,
              'dimension': 'ROWS',
              'length': op.count,
            },
          });
        case GrowColumns():
          requests.add({
            'appendDimension': {
              'sheetId': id,
              'dimension': 'COLUMNS',
              'length': op.count,
            },
          });
        case CopyFormat():
          requests.add({
            'copyPaste': {
              'source': _range(op.tab, op.from, op.from + 1, 0, op.cols),
              'destination': _range(
                op.tab,
                op.to,
                op.to + op.count,
                0,
                op.cols,
              ),
              'pasteType': 'PASTE_FORMAT',
            },
          });
        case CopyFormulas():
          // One copy per run of side-by-side formula columns.
          final cols = [...op.cols]..sort();
          var start = 0;
          for (var k = 1; k <= cols.length; k++) {
            if (k == cols.length || cols[k] != cols[k - 1] + 1) {
              requests.add({
                'copyPaste': {
                  'source': _range(
                    op.tab,
                    op.from,
                    op.from + 1,
                    cols[start],
                    cols[k - 1] + 1,
                  ),
                  'destination': _range(
                    op.tab,
                    op.to,
                    op.to + op.count,
                    cols[start],
                    cols[k - 1] + 1,
                  ),
                  'pasteType': 'PASTE_FORMULA',
                },
              });
              start = k;
            }
          }
        case DeleteRow():
          requests.add({
            'deleteDimension': {
              'range': {
                'sheetId': id,
                'dimension': 'ROWS',
                'startIndex': op.row,
                'endIndex': op.row + 1,
              },
            },
          });
        case HideColumn():
          requests.add({
            'updateDimensionProperties': {
              'range': {
                'sheetId': id,
                'dimension': 'COLUMNS',
                'startIndex': op.col,
                'endIndex': op.col + 1,
              },
              'properties': {'hiddenByUser': true},
              'fields': 'hiddenByUser',
            },
          });
      }
    }
    // Structure first (room for rows, columns), then the values.
    if (requests.isNotEmpty) {
      await _call('POST', ':batchUpdate', body: {'requests': requests});
    }
    if (values.isNotEmpty) {
      await _call(
        'POST',
        '/values:batchUpdate',
        body: {'valueInputOption': 'RAW', 'data': values},
      );
    }
  }
}
