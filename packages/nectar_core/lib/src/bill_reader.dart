// Reads the text of a bill or receipt (from the phone's or Mac's own text
// recognition) and picks out what an entry needs: the amount paid, the
// date, and the shop. Everything it fills is a guess for you to check.

import 'money.dart';
import 'statement/statement.dart' show parseStatementDate;

/// A piece of text found on a picture: where it is, 0 to 1 from the top
/// left.
class TextBox {
  TextBox(this.text, this.left, this.top, this.right, this.bottom);
  final String text;
  final double left, top, right, bottom;
  double get middle => (top + bottom) / 2;
  double get height => bottom - top;
}

/// The pieces of text as lines, top to bottom: pieces side by side ("Grand
/// Total" and "273.00" far to its right) are one line.
List<String> linesFromBoxes(List<TextBox> boxes) {
  final sorted = [...boxes.where((b) => b.text.trim().isNotEmpty)]
    ..sort((a, b) => a.middle.compareTo(b.middle));
  final rows = <List<TextBox>>[];
  for (final b in sorted) {
    final row = rows.isEmpty ? null : rows.last;
    if (row != null) {
      final top = row.map((x) => x.top).reduce((a, c) => a < c ? a : c);
      final bottom = row.map((x) => x.bottom).reduce((a, c) => a > c ? a : c);
      final mid = (top + bottom) / 2;
      final h = bottom - top;
      if ((b.middle - mid).abs() <= (h < b.height ? h : b.height) * 0.6) {
        row.add(b);
        continue;
      }
    }
    rows.add([b]);
  }
  return [
    for (final r in rows)
      ([...r]..sort((a, b) => a.left.compareTo(b.left)))
          .map((b) => b.text.trim())
          .join(' '),
  ];
}

class BillGuess {
  BillGuess({this.amount, this.date, this.shop});

  /// What was paid, in paise.
  final Paise? amount;
  final DateTime? date;
  final String? shop;

  bool get isEmpty => amount == null && date == null && shop == null;
}

// Strongest first: "Grand total" beats "Total".
const _totalWords = [
  'grand total',
  'net amount',
  'net payable',
  'amount payable',
  'total payable',
  'amount to pay',
  'to pay',
  'bill amount',
  'invoice total',
  'total amount',
  'amount due',
  'total due',
  'net total',
  'amount paid',
  'paid',
  'total',
  'amount',
];

// "Total" on these lines isn't what you paid.
final _notTotal = RegExp(
  r'sub\s*-?\s*total|total\s*(qty|quantity|items?|savings?|discount|tax|gst|'
  r'cgst|sgst|igst|mrp|weight|pcs)|you saved|savings|discount|round(ed)?\s*off|'
  r'\b(c|s|i)?gst\b|\bvat\b|\bcess\b|\btax\b|taxable|tendered|change\s+due|'
  r'\bchange\b|balance',
  caseSensitive: false,
);

final _money = RegExp(
  r'(?:₹|rs\.?|inr)?\s*([0-9]{1,3}(?:,[0-9]{2,3})+(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)(?![0-9])',
  caseSensitive: false,
);

/// The money amounts on [line], left to right.
List<(Paise, bool)> _amounts(String line) {
  final out = <(Paise, bool)>[];
  for (final m in _money.allMatches(line)) {
    final raw = m.group(1)!;
    final v = double.tryParse(raw.replaceAll(',', ''));
    if (v == null) continue;
    // Has paise or a rupee sign: surely money, not a count or a code.
    final sure =
        raw.contains('.') ||
        RegExp(r'₹|rs|inr', caseSensitive: false).hasMatch(m.group(0)!);
    out.add((rupeesToPaise(v), sure));
  }
  return out;
}

final _dateLike = [
  RegExp(r'\b\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4}\b'),
  RegExp(r'\b\d{4}-\d{1,2}-\d{1,2}\b'),
  RegExp(
    r'\b\d{1,2}[\s-]*(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*[\s,-]*\d{2,4}\b',
    caseSensitive: false,
  ),
  RegExp(
    r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*[\s-]*\d{1,2},?[\s-]*\d{2,4}\b',
    caseSensitive: false,
  ),
];

final _skipShop = RegExp(
  r'tax\s*invoice|invoice|receipt|cash\s*memo|bill\b|gstin|gst\s*no|fssai|'
  r'welcome|thank|phone|ph\b|tel\b|mob|www\.|@|date|time|order|table|'
  r'cashier|counter|token|kot\b|duplicate|original|copy',
  caseSensitive: false,
);

/// Reads [lines] of a bill, top to bottom. [today] keeps dates sensible.
BillGuess readBill(List<String> lines, {required DateTime today}) {
  final clean = [
    for (final l in lines) l.replaceAll(RegExp(r'\s+'), ' ').trim(),
  ].where((l) => l.isNotEmpty).toList();

  // Amount: the strongest "total" line with money on it (or just below).
  Paise? amount;
  var rank = _totalWords.length;
  for (var i = 0; i < clean.length; i++) {
    final low = clean[i].toLowerCase();
    if (_notTotal.hasMatch(low)) continue;
    final r = _totalWords.indexWhere(low.contains);
    if (r < 0 || r > rank) continue;
    var found = _amounts(low.replaceAll(RegExp(r'\d+\s*(items?|qty)'), ''));
    if (found.isEmpty && i + 1 < clean.length) found = _amounts(clean[i + 1]);
    if (found.isEmpty) continue;
    final v = found.last.$1;
    if (v <= 0) continue;
    // Same rank further down (a total printed again after taxes): the
    // later one is what was paid.
    if (r < rank || amount == null || r == rank) {
      amount = v;
      rank = r;
    }
  }
  // No total line: the largest amount with paise or a rupee sign.
  if (amount == null) {
    final sure = [
      for (final l in clean)
        if (!_notTotal.hasMatch(l))
          for (final (v, s) in _amounts(l))
            if (s && v > 0) v,
    ];
    if (sure.isNotEmpty) amount = sure.reduce((a, b) => a > b ? a : b);
  }

  // Date: the first one on the bill that isn't in the future or years old.
  DateTime? date;
  for (final l in clean) {
    for (final re in _dateLike) {
      for (final m in re.allMatches(l)) {
        final d = parseStatementDate(m.group(0)!.replaceAll(',', ' '));
        if (d == null) continue;
        final days = today.difference(d).inDays;
        if (days < -1 || days > 730) continue;
        date = d;
        break;
      }
      if (date != null) break;
    }
    if (date != null) break;
  }

  // Shop: the first line near the top that reads like a name.
  String? shop;
  for (final l in clean.take(8)) {
    if (_skipShop.hasMatch(l)) continue;
    final letters = RegExp(r'[A-Za-z]').allMatches(l).length;
    if (letters < 3 || letters < l.length * 0.6) continue;
    shop = _title(l);
    break;
  }
  return BillGuess(amount: amount, date: date, shop: shop);
}

/// "SRI BALAJI BHAVAN" → "Sri Balaji Bhavan"; mixed case is left as it is.
String _title(String s) {
  if (s != s.toUpperCase()) return s;
  return s
      .toLowerCase()
      .split(' ')
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
      .join(' ');
}
