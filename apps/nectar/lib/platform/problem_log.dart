// A short record of errors and crashes on this device, so a problem can
// be copied and pasted to Claude instead of described from memory. Kept
// on the device only, the last 300 lines. Nothing about your money is
// written here, only what went wrong and where.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class ProblemLog {
  ProblemLog._();
  static final instance = ProblemLog._();

  static const _keep = 300;
  File? _file;
  final List<String> _lines = [];
  String version = 'dev';

  /// Tests and the first launch: in memory only until [open].
  List<String> get lines => List.unmodifiable(_lines);

  Future<void> open() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/problems.log');
      if (await _file!.exists()) {
        _lines
          ..clear()
          ..addAll((await _file!.readAsLines()).takeLast(_keep));
      }
    } catch (_) {
      // Never let the log itself cause trouble.
    }
  }

  /// Notes a problem: [where] it happened and what [error] said.
  void note(String where, Object error, [StackTrace? stack]) {
    final at = DateTime.now().toIso8601String().substring(0, 19);
    final first = '$error'.split('\n').first;
    final trace = stack == null
        ? ''
        : '\n    ${stack.toString().split('\n').where((l) => l.contains('package:nectar')).take(4).join('\n    ')}';
    _lines.add('$at [$version] $where: $first$trace');
    while (_lines.length > _keep) {
      _lines.removeAt(0);
    }
    unawaited(_save());
  }

  Future<void> _save() async {
    try {
      await _file?.writeAsString('${_lines.join('\n')}\n');
    } catch (_) {}
  }

  Future<void> clear() async {
    _lines.clear();
    await _save();
  }

  /// Catches what nothing else caught: Flutter errors and async errors.
  void watch() {
    final before = FlutterError.onError;
    FlutterError.onError = (d) {
      note('Screen', d.exception, d.stack);
      before?.call(d);
    };
    PlatformDispatcher.instance.onError = (e, s) {
      note('App', e, s);
      return false;
    };
  }
}

extension<T> on List<T> {
  Iterable<T> takeLast(int n) => length <= n ? this : sublist(length - n);
}
