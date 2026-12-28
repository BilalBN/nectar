import 'dart:convert';
import 'dart:typed_data';

import 'package:nectar_core/nectar_core.dart';
import 'package:pdfrx/pdfrx.dart';

/// A statement file opened on this device: PDF, Excel (.xlsx) or CSV.
/// Everything happens here; nothing is sent anywhere.
sealed class StatementSource {}

class PdfSource extends StatementSource {
  PdfSource(this.words);
  final List<PdfWord> words;
}

class TableSource extends StatementSource {
  TableSource(this.rows);
  final List<List<String>> rows;
}

class WrongPassword implements Exception {}

var _pdfReady = false;

/// Tests set up the PDF library themselves.
void statementPdfIsReady() => _pdfReady = true;

/// Opens [bytes]. For a locked PDF, [askPassword] is called until it gives
/// the right password or null (cancel → [WrongPassword]).
Future<StatementSource> openStatement(
  String fileName,
  Uint8List bytes, {
  required Future<String?> Function(bool retry) askPassword,
}) async {
  final name = fileName.toLowerCase();
  if (name.endsWith('.csv') || name.endsWith('.txt')) {
    return TableSource(parseCsv(utf8.decode(bytes, allowMalformed: true)));
  }
  if (name.endsWith('.xlsx')) {
    final wb = XlsxWorkbook.decode(bytes);
    // The tab with the most rows is the statement.
    final sheet = wb.sheets.values.reduce(
      (a, b) => a.length >= b.length ? a : b,
    );
    return TableSource([
      for (final r in sheet) [for (final c in r) c?.text ?? ''],
    ]);
  }
  if (name.endsWith('.xls')) {
    throw const FormatException(
      'Old .xls files can\'t be read. Open it and save as .xlsx or .csv, '
      'or download the PDF.',
    );
  }
  if (!_pdfReady) {
    await pdfrxFlutterInitialize();
    _pdfReady = true;
  }
  var tries = 0;
  var cancelled = false;
  final PdfDocument doc;
  try {
    doc = await PdfDocument.openData(
      bytes,
      passwordProvider: () async {
        final p = await askPassword(tries++ > 0);
        if (p == null) cancelled = true;
        return p;
      },
      firstAttemptByEmptyPassword: true,
    );
  } on PdfPasswordException {
    if (cancelled) throw WrongPassword();
    rethrow;
  }
  try {
    return PdfSource(await _words(doc));
  } finally {
    await doc.dispose();
  }
}

/// Words with their positions, [PdfWord.top] measured down from the top.
Future<List<PdfWord>> _words(PdfDocument doc) async {
  final out = <PdfWord>[];
  for (var p = 0; p < doc.pages.length; p++) {
    final page = doc.pages[p];
    final t = await page.loadText();
    if (t == null) continue;
    final s = t.fullText;
    final r = t.charRects;
    final h = page.height;
    var buf = StringBuffer();
    double? x0, x1, top, bottom;
    void flush() {
      if (buf.isNotEmpty) {
        out.add(PdfWord(p, x0!, x1!, top!, bottom!, buf.toString()));
      }
      buf = StringBuffer();
      x0 = null;
    }

    for (var i = 0; i < s.length && i < r.length; i++) {
      final c = s[i];
      if (c.trim().isEmpty) {
        flush();
        continue;
      }
      final rr = r[i];
      final ct = h - rr.top, cb = h - rr.bottom;
      // A new word when the text jumps back, leaves a gap or changes line.
      if (x0 != null &&
          (rr.left < x1! - 1 ||
              rr.left - x1 > 4 ||
              cb < top! ||
              ct > bottom!)) {
        flush();
      }
      buf.write(c);
      if (x0 == null) {
        x0 = rr.left;
        x1 = rr.right;
        top = ct;
        bottom = cb;
      } else {
        if (rr.right > x1!) x1 = rr.right;
        if (ct < top!) top = ct;
        if (cb > bottom!) bottom = cb;
      }
    }
    flush();
  }
  return out;
}

/// Reads an opened file into statement rows.
ReadStatement readStatement(
  StatementSource src,
  Map<String, StatementLayout> layouts,
) => switch (src) {
  PdfSource(:final words) => readPdfStatement(words, layouts: layouts),
  TableSource(:final rows) => readTableStatement(rows, layouts: layouts),
};
