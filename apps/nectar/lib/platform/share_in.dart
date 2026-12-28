import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// A file handed to Nectar from another app.
class SharedFile {
  SharedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;

  bool get isPdf => name.toLowerCase().endsWith('.pdf');
  bool get isImage => RegExp(
    r'\.(jpe?g|png|heic|heif|webp)$',
    caseSensitive: false,
  ).hasMatch(name);
}

/// What came in together: files, or text (a bank SMS, say).
class SharedBatch {
  SharedBatch({this.files = const [], this.text});
  final List<SharedFile> files;
  final String? text;
  bool get isEmpty => files.isEmpty && (text == null || text!.trim().isEmpty);
}

/// Things shared into Nectar: the phone's Share menu (Android), or files
/// dragged onto the window (Mac). They wait here until the app is open and
/// unlocked.
class ShareIn {
  ShareIn._();
  static final instance = ShareIn._();

  static const _channel = MethodChannel('nectar/share');
  final _waiting = <SharedBatch>[];
  void Function()? onArrived;

  bool get hasWaiting => _waiting.isNotEmpty;

  /// The next batch to handle, if any.
  SharedBatch? take() => _waiting.isEmpty ? null : _waiting.removeAt(0);

  void add(SharedBatch b) {
    if (b.isEmpty) return;
    _waiting.add(b);
    onArrived?.call();
  }

  /// Android: what was shared to open the app, and anything shared while
  /// it's running.
  Future<void> start() async {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') add(await _read(call.arguments));
    });
    try {
      add(await _read(await _channel.invokeMethod<Object?>('take')));
    } on PlatformException {
      // Nothing shared.
    } on MissingPluginException {
      // Older builds without the share handler.
    }
  }

  Future<SharedBatch> _read(Object? raw) async {
    if (raw is! Map) return SharedBatch();
    final files = <SharedFile>[];
    for (final f in (raw['files'] as List?) ?? const []) {
      final m = f as Map;
      final file = File(m['path'] as String);
      if (!file.existsSync()) continue;
      files.add(SharedFile(m['name'] as String, await file.readAsBytes()));
      // The copy Android made for us isn't needed once read.
      try {
        file.deleteSync();
      } on FileSystemException {
        // Cleared with the cache anyway.
      }
    }
    return SharedBatch(files: files, text: raw['text'] as String?);
  }
}
