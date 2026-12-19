// A small .xlsx reader: just the cell values, which is all Nectar needs for
// your sheets and for bank statements downloaded as Excel files.
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// A cell's value as Excel stores it.
sealed class XCell {
  const XCell();

  /// The value as text, the way a statement reader wants it.
  String get text;
}

class XText extends XCell {
  const XText(this.value);
  final String value;
  @override
  String get text => value;
}

class XNumber extends XCell {
  const XNumber(this.value);

  /// An int when Excel stored a whole number, else a double.
  final num value;
  @override
  String get text => value.toString();
}

class XDate extends XCell {
  const XDate(this.value);
  final DateTime value;
  @override
  String get text {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(value.day)}/${two(value.month)}/${value.year}';
  }
}

class XBool extends XCell {
  const XBool(this.value);
  final bool value;
  @override
  String get text => value ? 'TRUE' : 'FALSE';
}

/// A formula, with the value Excel last calculated for it (if saved).
class XFormula extends XCell {
  const XFormula(this.formula, this.cached);
  final String formula;
  final XCell? cached;
  @override
  String get text => cached?.text ?? '';
}

class XlsxWorkbook {
  XlsxWorkbook(this.sheets);

  /// Tab name → rows → cells (null where empty).
  final Map<String, List<List<XCell?>>> sheets;

  static XlsxWorkbook decode(List<int> bytes) {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException(
        'This isn\'t an .xlsx file. If it\'s an old .xls, open it and save '
        'it as .xlsx or .csv first.',
      );
    }
    String? read(String path) {
      final f = zip.findFile(path);
      if (f == null) return null;
      return utf8.decode(f.content, allowMalformed: true);
    }

    final shared = <String>[];
    final ss = read('xl/sharedStrings.xml');
    if (ss != null) {
      for (final si in XmlDocument.parse(ss).findAllElements('si')) {
        shared.add(si.findAllElements('t').map((t) => t.innerText).join());
      }
    }

    // Which cell styles are dates.
    final dateStyles = <int>{};
    final styles = read('xl/styles.xml');
    if (styles != null) {
      final doc = XmlDocument.parse(styles);
      final custom = <int, String>{};
      for (final f in doc.findAllElements('numFmt')) {
        custom[int.parse(f.getAttribute('numFmtId')!)] =
            f.getAttribute('formatCode') ?? '';
      }
      final xfs = doc.findAllElements('cellXfs').firstOrNull;
      if (xfs != null) {
        var i = 0;
        for (final xf in xfs.findElements('xf')) {
          final id = int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0;
          if (_isDateFormat(id, custom[id])) dateStyles.add(i);
          i++;
        }
      }
    }

    // Tab names → sheet files.
    final rels = <String, String>{};
    final relXml = read('xl/_rels/workbook.xml.rels');
    if (relXml != null) {
      for (final r in XmlDocument.parse(
        relXml,
      ).findAllElements('Relationship')) {
        var target = r.getAttribute('Target') ?? '';
        if (target.startsWith('/')) {
          target = target.substring(1);
        } else {
          target = 'xl/$target';
        }
        rels[r.getAttribute('Id') ?? ''] = target;
      }
    }
    final sheets = <String, List<List<XCell?>>>{};
    final wb = read('xl/workbook.xml');
    if (wb == null) throw const FormatException('Not an Excel workbook');
    for (final s in XmlDocument.parse(wb).findAllElements('sheet')) {
      final name = s.getAttribute('name') ?? '';
      final rid =
          s.getAttribute('r:id') ??
          s.attributes
              .where((a) => a.name.local == 'id')
              .map((a) => a.value)
              .firstOrNull;
      final path = rels[rid];
      final xml = path == null ? null : read(path);
      if (xml == null) continue;
      sheets[name] = _readSheet(xml, shared, dateStyles);
    }
    return XlsxWorkbook(sheets);
  }

  static bool _isDateFormat(int id, String? code) {
    if ((id >= 14 && id <= 22) || (id >= 45 && id <= 47)) return true;
    if (code == null) return false;
    final c = code
        .replaceAll(RegExp(r'"[^"]*"'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .toLowerCase();
    return c.contains('d') || c.contains('y') || c.contains('mmm');
  }

  static List<List<XCell?>> _readSheet(
    String xml,
    List<String> shared,
    Set<int> dateStyles,
  ) {
    final rows = <List<XCell?>>[];
    for (final row in XmlDocument.parse(xml).findAllElements('row')) {
      final ri =
          (int.tryParse(row.getAttribute('r') ?? '') ?? rows.length + 1) - 1;
      while (rows.length <= ri) {
        rows.add(<XCell?>[]);
      }
      final cells = rows[ri];
      var next = 0;
      for (final c in row.findElements('c')) {
        final ref = c.getAttribute('r');
        final col = ref == null ? next : _colIndex(ref);
        next = col + 1;
        final value = _cellValue(c, shared, dateStyles);
        while (cells.length <= col) {
          cells.add(null);
        }
        cells[col] = value;
      }
    }
    return rows;
  }

  static int _colIndex(String ref) {
    var n = 0;
    for (final ch in ref.codeUnits) {
      if (ch >= 65 && ch <= 90) {
        n = n * 26 + (ch - 64);
      } else {
        break;
      }
    }
    return n - 1;
  }

  static XCell? _cellValue(XmlElement c, List<String> shared, Set<int> dates) {
    final t = c.getAttribute('t');
    final style = int.tryParse(c.getAttribute('s') ?? '') ?? 0;
    final v = c.findElements('v').firstOrNull?.innerText;
    XCell? plain() {
      switch (t) {
        case 's':
          final i = int.tryParse(v ?? '');
          return i == null || i >= shared.length ? null : XText(shared[i]);
        case 'inlineStr':
          return XText(c.findAllElements('t').map((e) => e.innerText).join());
        case 'str':
          return v == null ? null : XText(v);
        case 'b':
          return v == null ? null : XBool(v == '1');
        case 'e':
          return null;
        default:
          if (v == null || v.isEmpty) return null;
          final n = num.tryParse(v);
          if (n == null) return XText(v);
          if (dates.contains(style)) return XDate(_serialToDate(n));
          final whole =
              !v.contains('.') && !v.contains('E') && !v.contains('e');
          return XNumber(whole ? n.toInt() : n.toDouble());
      }
    }

    final f = c.findElements('f').firstOrNull;
    if (f != null && f.innerText.isNotEmpty) {
      return XFormula(f.innerText, plain());
    }
    return plain();
  }

  /// Excel day numbers count from 30 Dec 1899.
  static DateTime _serialToDate(num serial) {
    final days = serial.floor();
    return DateTime.utc(1899, 12, 30).add(Duration(days: days));
  }
}

/// Writes a plain workbook (text, numbers, dates, formulas). Used by tests
/// and to hand files back in Excel format.
List<int> encodeXlsx(Map<String, List<List<Object?>>> tabs) {
  String esc(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s);
  String col(int i) {
    var s = '';
    var n = i + 1;
    while (n > 0) {
      final r = (n - 1) % 26;
      s = String.fromCharCode(65 + r) + s;
      n = (n - 1) ~/ 26;
    }
    return s;
  }

  final names = tabs.keys.toList();
  final arc = Archive();
  void add(String path, String text) {
    final data = utf8.encode(text);
    arc.addFile(ArchiveFile(path, data.length, data));
  }

  add(
    '[Content_Types].xml',
    '<?xml version="1.0" encoding="UTF-8"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '${[for (var i = 0; i < names.length; i++) '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}'
        '</Types>',
  );
  add(
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
  );
  add(
    'xl/workbook.xml',
    '<?xml version="1.0" encoding="UTF-8"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
        '${[for (var i = 0; i < names.length; i++) '<sheet name="${esc(names[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
        '</sheets></workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '${[for (var i = 0; i < names.length; i++) '<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>'].join()}'
        '<Relationship Id="rId${names.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>',
  );
  add(
    'xl/styles.xml',
    '<?xml version="1.0" encoding="UTF-8"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="1"><font/></fonts><fills count="1"><fill/></fills>'
        '<borders count="1"><border/></borders>'
        '<cellStyleXfs count="1"><xf/></cellStyleXfs>'
        '<cellXfs count="2"><xf numFmtId="0"/><xf numFmtId="14" applyNumberFormat="1"/></cellXfs>'
        '</styleSheet>',
  );
  for (var i = 0; i < names.length; i++) {
    final rows = tabs[names[i]]!;
    final b = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>',
    );
    for (var r = 0; r < rows.length; r++) {
      b.write('<row r="${r + 1}">');
      for (var c = 0; c < rows[r].length; c++) {
        final v = rows[r][c];
        final ref = '${col(c)}${r + 1}';
        switch (v) {
          case null:
            break;
          case num():
            b.write('<c r="$ref"><v>$v</v></c>');
          case DateTime():
            final serial = DateTime.utc(
              v.year,
              v.month,
              v.day,
            ).difference(DateTime.utc(1899, 12, 30)).inDays;
            b.write('<c r="$ref" s="1"><v>$serial</v></c>');
          case XlsxFormula(:final formula):
            b.write('<c r="$ref"><f>${esc(formula)}</f></c>');
          default:
            b.write(
              '<c r="$ref" t="inlineStr"><is><t>${esc(v.toString())}</t></is></c>',
            );
        }
      }
      b.write('</row>');
    }
    b.write('</sheetData></worksheet>');
    add('xl/worksheets/sheet${i + 1}.xml', b.toString());
  }
  return ZipEncoder().encode(arc);
}

/// A formula cell for [encodeXlsx], e.g. XlsxFormula('240+390').
class XlsxFormula {
  const XlsxFormula(this.formula);
  final String formula;
}
