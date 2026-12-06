import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:nectar_core/nectar_core.dart';

/// A problem talking to the sync server, in words you can act on.
class SyncError implements Exception {
  SyncError(this.message, {this.offline = false, this.signedOut = false});
  final String message;
  final bool offline;
  final bool signedOut;
  @override
  String toString() => message;
}

/// The Nectar sync server's HTTP API. Everything sent in [SyncTransport]
/// calls is already sealed on this device.
class SyncApi implements SyncTransport {
  SyncApi(String server, {this.token, http.Client? client})
    : base = normalizeServer(server),
      _http = client ?? http.Client();

  final String base;
  String? token;
  final http.Client _http;

  static const timeout = Duration(seconds: 25);

  /// "nectar.gridnovatech.in" → "https://nectar.gridnovatech.in".
  static String normalizeServer(String s) {
    var t = s.trim();
    if (t.endsWith('/')) t = t.substring(0, t.length - 1);
    if (!t.startsWith('http://') && !t.startsWith('https://')) t = 'https://$t';
    return t;
  }

  Future<Map<String, Object?>> _call(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse('$base$path').replace(queryParameters: query);
    final headers = {
      'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
    };
    http.Response r;
    try {
      final req = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) req.body = jsonEncode(body);
      r = await http.Response.fromStream(
        await _http.send(req).timeout(timeout),
      );
    } on SocketException {
      throw SyncError(
        'Can’t reach $base. Check the internet connection.',
        offline: true,
      );
    } on TimeoutException {
      throw SyncError('$base took too long to answer.', offline: true);
    } on http.ClientException catch (e) {
      throw SyncError('Can’t reach $base (${e.message}).', offline: true);
    } on HandshakeException {
      throw SyncError(
        '$base’s security certificate isn’t valid yet.',
        offline: true,
      );
    }
    Map<String, Object?> j = {};
    try {
      j = jsonDecode(r.body) as Map<String, Object?>;
    } catch (_) {}
    if (r.statusCode >= 200 && r.statusCode < 300) return j;
    final detail = j['detail'];
    final msg = detail is String ? detail : 'Server said ${r.statusCode}.';
    throw SyncError(msg, signedOut: r.statusCode == 401);
  }

  Future<bool> health() async =>
      (await _call('GET', '/v1/health'))['status'] == 'ok';

  /// True once any device has set up sync on this server.
  Future<bool> hasBook() async =>
      (await _call('GET', '/v1/health'))['ready'] == true;

  /// First device, or recovery: setup code from the droplet → sign-in.
  Future<String> setup(String code, String deviceName) async =>
      (await _call(
            'POST',
            '/v1/setup',
            body: {'code': code, 'device_name': deviceName},
          ))['token']
          as String;

  Future<String> invite() async =>
      (await _call('POST', '/v1/invites'))['invite'] as String;

  Future<String> join(String invite, String deviceName) async =>
      (await _call(
            'POST',
            '/v1/join',
            body: {'invite': invite, 'device_name': deviceName},
          ))['token']
          as String;

  Future<(List<Map<String, Object?>>, String)> devices() async {
    final j = await _call('GET', '/v1/devices');
    return (
      (j['devices'] as List).cast<Map<String, Object?>>(),
      j['you'] as String,
    );
  }

  Future<void> removeDevice(String id) => _call('DELETE', '/v1/devices/$id');

  @override
  Future<void> push(List<SealedOp> ops) => _call(
    'POST',
    '/v1/ops',
    body: {
      'ops': [
        for (final o in ops) {'id': o.id, 'blob': o.blob},
      ],
    },
  );

  @override
  Future<PullPage> pull(int sinceSeq) async {
    final j = await _call(
      'GET',
      '/v1/ops',
      query: {'since': '$sinceSeq', 'limit': '500'},
    );
    return PullPage(
      [
        for (final o in (j['ops'] as List).cast<Map<String, Object?>>())
          SealedOp(
            id: o['id'] as String,
            blob: o['blob'] as String,
            seq: o['seq'] as int,
          ),
      ],
      j['last_seq'] as int,
      more: j['more'] as bool,
    );
  }
}
