import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nectar_core/nectar_core.dart';

import 'claim_bills.dart';
import 'statement_file.dart';

const _channel = MethodChannel('nectar/photo');

/// Tests: stands in for the device's text recognition.
@visibleForTesting
Future<List<String>?> Function(String name, Uint8List bytes)? billLinesForTests;

/// Bills can be read on this device: the Mac's and Android's own text
/// recognition. Nothing is sent anywhere.
bool get billReadingSupported => Platform.isMacOS || Platform.isAndroid;

/// The lines of text on a bill (a photo or a PDF), top to bottom, or null
/// when nothing could be read.
Future<List<String>?> readBillLines(String name, Uint8List bytes) async {
  if (billLinesForTests != null) return billLinesForTests!(name, bytes);
  if (name.toLowerCase().endsWith('.pdf')) return _pdfLines(name, bytes);
  if (!billReadingSupported) return null;
  return _photoLines(bytes);
}

/// What a bill says: amount, date and shop, as guesses to check.
Future<BillGuess?> readBillFile(
  String name,
  Uint8List bytes, {
  required DateTime today,
}) async {
  try {
    final lines = await readBillLines(name, bytes);
    if (lines == null || lines.isEmpty) return null;
    final g = readBill(lines, today: today);
    return g.isEmpty ? null : g;
  } on Exception {
    return null;
  }
}

Future<List<String>?> _photoLines(Uint8List bytes) async {
  try {
    final raw = await _channel.invokeMethod<List<Object?>>('readText', {
      'bytes': bytes,
    });
    if (raw == null) return null;
    return linesFromBoxes([
      for (final r in raw)
        if (r is List && r.length == 5)
          TextBox(
            r[0] as String,
            (r[1] as num).toDouble(),
            (r[2] as num).toDouble(),
            (r[3] as num).toDouble(),
            (r[4] as num).toDouble(),
          ),
    ]);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// A PDF bill: its own text if it has some, else its first page drawn and
/// read like a photo (a scan).
Future<List<String>?> _pdfLines(String name, Uint8List bytes) async {
  final src = await openStatement(name, bytes, askPassword: (_) async => null);
  if (src is PdfSource && src.words.length >= 5) {
    return linesFromBoxes([
      for (final w in src.words)
        // Pages one under the other.
        TextBox(
          w.text,
          w.x0,
          w.top + w.page * 10000,
          w.x1,
          w.bottom + w.page * 10000,
        ),
    ]);
  }
  if (!billReadingSupported) return null;
  final pages = await pdfForReport(bytes, true);
  if (pages.isEmpty) return null;
  return _photoLines(pages.first);
}
