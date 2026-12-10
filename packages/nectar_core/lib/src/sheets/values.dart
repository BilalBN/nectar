// How cells are read and written, so Nectar and Google Sheets compare the
// same way.
//
// Sheets is read with valueRenderOption FORMULA and dateTimeRenderOption
// SERIAL_NUMBER: typed cells come back as numbers, text or true/false,
// dates as day numbers, and formula cells as "=..." text (Nectar never
// writes those).

import '../money.dart';

/// Day 0 of Google Sheets and Excel dates.
final _epoch = DateTime.utc(1899, 12, 30);

num dateToSerial(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).difference(_epoch).inDays;

DateTime serialToDate(num n) => _epoch.add(Duration(days: n.floor()));

bool isFormula(Object? v) => v is String && v.startsWith('=');

/// What a value looks like for comparing: dates as 2026-12-11, numbers
/// with at most two decimals and no trailing zeros, text trimmed with
/// single spaces, empty as ''.
String norm(Object? v) {
  if (v == null) return '';
  if (v is DateTime) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${v.year}-${two(v.month)}-${two(v.day)}';
  }
  if (v is bool) return v ? 'TRUE' : 'FALSE';
  if (v is num) {
    final r = (v * 100).round() / 100;
    if (r == r.roundToDouble()) return r.toInt().toString();
    return r.toString();
  }
  final s = v.toString().trim().replaceAll(RegExp(r'\s+'), ' ');
  return s;
}

/// What Nectar sends to Sheets for a value.
Object? toCell(Object? v) => switch (v) {
  null => '',
  DateTime() => dateToSerial(v),
  _ => v,
};

/// Reading typed cells back.
String? cellText(Object? v) {
  if (v == null || isFormula(v)) return null;
  final s = norm(v);
  return s.isEmpty ? null : s;
}

num? cellNum(Object? v) {
  if (v == null) return null;
  if (v is num) return v;
  // A typed sum like "=240+390" is worked out; other formulas aren't ours.
  if (isFormula(v)) return evaluateArithmetic(v as String);
  final s = v.toString().replaceAll(',', '').replaceAll('₹', '').trim();
  if (s.isEmpty) return null;
  if (s.endsWith('%')) {
    final p = num.tryParse(s.substring(0, s.length - 1).trim());
    return p == null ? null : p / 100;
  }
  return num.tryParse(s);
}

DateTime? cellDate(Object? v) {
  if (v == null || isFormula(v)) return null;
  if (v is num) return serialToDate(v);
  if (v is DateTime) return DateTime.utc(v.year, v.month, v.day);
  final s = v.toString().trim();
  final iso = DateTime.tryParse(s);
  if (iso != null) return DateTime.utc(iso.year, iso.month, iso.day);
  // 11/12/2026 or 11-12-2026, day first (India).
  final m = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})$').firstMatch(s);
  if (m != null) {
    var y = int.parse(m[3]!);
    if (y < 100) y += 2000;
    return DateTime.utc(y, int.parse(m[2]!), int.parse(m[1]!));
  }
  return null;
}

/// "A", "B", ... "AA" for a zero-based column.
String columnName(int col) {
  var n = col + 1;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}
