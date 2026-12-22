// Reads bank statements (PDF, Excel or CSV) without knowing the bank.
//
// The reader finds the column headings itself ("Date", "Narration",
// "Withdrawal", "Deposit", "Balance"...), reads each row, and then checks
// its own work: every row must agree with the running balance
// (previous balance ± amount = new balance). A statement that doesn't add
// up is reported, never guessed.
import 'dart:math' as math;

import '../model.dart';
import '../money.dart';

/// What a statement column holds.
enum ColumnRole {
  date('Date'),
  description('Description'),
  reference('Reference'),
  valueDate('Value date'),
  debit('Money out'),
  credit('Money in'),
  amount('Amount'),
  drCr('Dr / Cr'),
  balance('Balance'),
  ignore('Ignore');

  const ColumnRole(this.label);
  final String label;

  bool get isMoney =>
      this == debit || this == credit || this == amount || this == balance;
}

/// Column roles you chose for a bank whose layout Nectar couldn't read on
/// its own. Saved, so every later statement from that bank reads by itself.
class StatementLayout {
  StatementLayout({required this.signature, required this.roles});

  /// The column headings, lower-cased and joined: identifies the bank's
  /// layout.
  final String signature;
  final List<ColumnRole> roles;

  Map<String, Object?> toJson() => {
    'signature': signature,
    'roles': [for (final r in roles) r.name],
  };

  static StatementLayout fromJson(Map<String, Object?> j) => StatementLayout(
    signature: j['signature'] as String,
    roles: [
      for (final r in (j['roles'] as List).cast<String>())
        ColumnRole.values.firstWhere(
          (v) => v.name == r,
          orElse: () => ColumnRole.ignore,
        ),
    ],
  );
}

/// One row of a statement.
class StatementLine {
  StatementLine({
    required this.index,
    required this.date,
    required this.narration,
    required this.amount,
    this.balance,
    this.reference,
  });

  /// Position in the statement, from 0.
  final int index;
  final DateTime date;
  final String narration;

  /// Positive = money came in, negative = money went out.
  final Paise amount;
  final Paise? balance;
  final String? reference;

  bool get isIn => amount > 0;
}

/// A statement that has been read, with the reader's own check.
class ReadStatement {
  ReadStatement({
    required this.lines,
    required this.headers,
    required this.roles,
    this.balanceRowsChecked = 0,
    List<int>? brokenRows,
    List<String>? warnings,
    this.holder,
    this.accountNumber,
    this.isCard = false,
    this.totalsChecked = false,
  }) : brokenRows = brokenRows ?? [],
       warnings = warnings ?? [];

  final List<StatementLine> lines;

  /// Column headings as printed, and what Nectar took each one to be.
  final List<String> headers;
  final List<ColumnRole> roles;

  /// Rows whose running balance was checked, and the ones that didn't add up.
  final int balanceRowsChecked;
  final List<int> brokenRows;
  final List<String> warnings;

  /// From the letterhead: "MR BILAL BIN NAZAR" and the account number, when
  /// the bank prints them.
  final String? holder;
  final String? accountNumber;

  /// A credit card statement: purchases out, payments and refunds in.
  final bool isCard;

  /// The rows' total purchases and payments match the totals the
  /// statement prints itself (card statements have no running balance).
  final bool totalsChecked;

  /// Last four digits of [accountNumber].
  String? get last4 {
    final d = accountNumber?.replaceAll(RegExp(r'[^0-9]'), '') ?? '';
    return d.length >= 4 ? d.substring(d.length - 4) : null;
  }

  String get signature => layoutSignature(headers);

  bool get hasBalance => roles.contains(ColumnRole.balance);

  /// Read and every running balance agrees.
  bool get addsUp =>
      lines.isNotEmpty &&
      ((brokenRows.isEmpty && balanceRowsChecked > 0) || totalsChecked);

  /// Money out (purchases, charges) and in (payments, refunds), as
  /// positive amounts.
  Paise get totalOut =>
      lines.fold(0, (a, l) => l.amount < 0 ? a - l.amount : a);
  Paise get totalIn => lines.fold(0, (a, l) => l.amount > 0 ? a + l.amount : a);

  DateTime? get from => lines.isEmpty ? null : lines.first.date;
  DateTime? get to => lines.isEmpty ? null : lines.last.date;

  /// Balance before the first row.
  Paise? get opening {
    if (lines.isEmpty || lines.first.balance == null) return null;
    return lines.first.balance! - lines.first.amount;
  }

  Paise? get closing => lines.isEmpty ? null : lines.last.balance;

  /// The balance at the end of [day], or before the first row if earlier.
  Paise? balanceOn(DateTime day) {
    final d = dateOnly(day);
    Paise? last = opening;
    for (final l in lines) {
      if (dateOnly(l.date).isAfter(d)) break;
      if (l.balance != null) last = l.balance;
    }
    return last;
  }
}

/// Thrown when nothing in the file looks like a statement table.
class StatementReadError implements Exception {
  StatementReadError(this.message, {this.headers, this.roles});
  final String message;

  /// The best header row found, for you to set the columns by hand.
  final List<String>? headers;
  final List<ColumnRole>? roles;

  @override
  String toString() => message;
}

String layoutSignature(List<String> headers) => headers
    .map((h) => h.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim())
    .where((h) => h.isNotEmpty)
    .join('|');

// ------------------------------------------------------------ headings

/// What a heading most likely means, or null if it's not a heading word.
ColumnRole? roleOfHeading(String text) {
  final t = ' ${text.toLowerCase().replaceAll(RegExp(r'[^a-z/ ]+'), ' ')} '
      .replaceAll(RegExp(r'\s+'), ' ');
  bool has(String w) => t.contains(' $w ');
  bool part(String w) => t.contains(w);
  if (part('balance')) return ColumnRole.balance;
  if (part('withdraw') || part('debit') || has('dr') || part('paid out')) {
    return ColumnRole.debit;
  }
  if (part('deposit') || part('credit') || has('cr') || part('paid in')) {
    return ColumnRole.credit;
  }
  if (has('dr/cr') || has('cr/dr') || part('dr / cr') || has('type')) {
    return ColumnRole.drCr;
  }
  if ((has('value') || has('val')) && (has('date') || has('dt'))) {
    return ColumnRole.valueDate;
  }
  if (has('date') || has('dt')) return ColumnRole.date;
  if (part('narration') ||
      part('description') ||
      part('particular') ||
      part('details') ||
      part('remark')) {
    return ColumnRole.description;
  }
  if (part('chq') || part('cheque') || has('ref') || part('reference')) {
    return ColumnRole.reference;
  }
  if (part('amount') || has('amt')) return ColumnRole.amount;
  return null;
}

/// Roles for a whole header row: the first date column is the date, later
/// ones are value dates.
List<ColumnRole> rolesForHeadings(List<String> headings) {
  final out = <ColumnRole>[];
  for (final h in headings) {
    var r = roleOfHeading(h) ?? ColumnRole.ignore;
    if (r == ColumnRole.date && out.contains(ColumnRole.date)) {
      r = ColumnRole.valueDate;
    }
    if (r == ColumnRole.description && out.contains(ColumnRole.description)) {
      r = ColumnRole.ignore;
    }
    out.add(r);
  }
  return out;
}

bool _usable(List<ColumnRole> r) =>
    r.contains(ColumnRole.date) &&
    (r.contains(ColumnRole.debit) ||
        r.contains(ColumnRole.credit) ||
        r.contains(ColumnRole.amount));

// ------------------------------------------------------- values in cells

final _num = RegExp(
  r'^\(?([-+]?)(?:rs\.?|inr|₹)?\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)\)?\s*(cr|dr)?\.?$',
  caseSensitive: false,
);

/// A money value as printed: "17,042.00", "1,500.00 Cr", "(250.00)".
/// [strict] needs a decimal point, so reference numbers aren't taken as
/// money in PDFs.
({Paise value, String? side})? parseMoneyCell(
  String raw, {
  bool strict = false,
}) {
  final s = raw.trim();
  if (s.isEmpty || s == '-') return null;
  final m = _num.firstMatch(s);
  if (m == null) return null;
  final digits = m.group(2)!;
  if (strict && !digits.contains('.')) return null;
  final v = parseAmountToken(digits.replaceAll(',', ''));
  if (v == null) return null;
  final neg = m.group(1) == '-' || (s.startsWith('(') && s.endsWith(')'));
  return (value: neg ? -v : v, side: m.group(3)?.toLowerCase());
}

const _monthNames = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

/// Dates as Indian banks print them, day first: 01/06/26, 01-06-2026,
/// 01-Jun-2026, 01 Jun 26, 2026-06-01.
DateTime? parseStatementDate(String raw) {
  final s = raw.trim().toLowerCase();
  int year(String y) {
    final v = int.parse(y);
    return y.length <= 2 ? 2000 + v : v;
  }

  DateTime? make(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31 || y < 1990 || y > 2100) {
      return null;
    }
    final dt = DateTime.utc(y, m, d);
    return dt.month == m ? dt : null;
  }

  var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(s);
  if (m != null) {
    return make(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2}|\d{4})$').firstMatch(s);
  if (m != null) {
    return make(year(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  }
  m = RegExp(r'^(\d{1,2})[-/. ]?([a-z]{3})[a-z]*[-/., ]*(\d{2}|\d{4})$')
      .firstMatch(s);
  if (m != null) {
    final mon = _monthNames.indexOf(m[2]!);
    if (mon < 0) return null;
    return make(year(m[3]!), mon + 1, int.parse(m[1]!));
  }
  return null;
}

// ------------------------------------------------------- PDF statements

/// A word on a PDF page. Coordinates in points, [top] measured down from
/// the top of the page.
class PdfWord {
  PdfWord(this.page, this.x0, this.x1, this.top, this.bottom, this.text);
  final int page;
  final double x0, x1, top, bottom;
  final String text;
  double get cx => (x0 + x1) / 2;
  double get height => bottom - top;
}

class _Line {
  _Line(this.page, this.words);
  final int page;
  final List<PdfWord> words;
  double get top => words.map((w) => w.top).reduce((a, b) => a < b ? a : b);
  double get bottom =>
      words.map((w) => w.bottom).reduce((a, b) => a > b ? a : b);
  String get text => words.map((w) => w.text).join(' ');
}

class _Column {
  _Column(this.text, this.x0, this.x1, this.role);
  final String text;
  final double x0, x1;
  ColumnRole role;
  double get cx => (x0 + x1) / 2;
}

List<_Line> _lines(List<PdfWord> words) {
  final byPage = <int, List<PdfWord>>{};
  for (final w in words) {
    if (w.text.trim().isEmpty) continue;
    (byPage[w.page] ??= []).add(w);
  }
  final out = <_Line>[];
  for (final page in byPage.keys.toList()..sort()) {
    final ws = byPage[page]!..sort((a, b) => a.top.compareTo(b.top));
    final lines = <List<PdfWord>>[];
    for (final w in ws) {
      final tol = (w.height * 0.5).clamp(1.5, 4.0);
      final hit = lines.where((l) => (l.first.top - w.top).abs() <= tol);
      if (hit.isEmpty) {
        lines.add([w]);
      } else {
        hit.first.add(w);
      }
    }
    for (final l in lines) {
      l.sort((a, b) => a.x0.compareTo(b.x0));
      out.add(_Line(page, l));
    }
  }
  return out;
}

/// Groups header words into column headings by the gaps between them.
List<_Column> _headerColumns(_Line line) {
  final ws = line.words;
  final h = ws.map((w) => w.height).reduce((a, b) => a + b) / ws.length;
  final gap = (h * 0.9).clamp(3.0, 9.0);
  final groups = <List<PdfWord>>[];
  for (final w in ws) {
    if (groups.isNotEmpty && w.x0 - groups.last.last.x1 <= gap) {
      // Two headings that each name a role stay apart ("Date Narration").
      final prev = groups.last.map((x) => x.text).join(' ');
      final both = roleOfHeading(prev) != null && roleOfHeading(w.text) != null;
      final sameRole = roleOfHeading('$prev ${w.text}') == roleOfHeading(prev);
      if (!both || sameRole) {
        groups.last.add(w);
        continue;
      }
    }
    groups.add([w]);
  }
  final texts = [for (final g in groups) g.map((w) => w.text).join(' ')];
  final roles = rolesForHeadings(texts);
  return [
    for (var i = 0; i < groups.length; i++)
      _Column(texts[i], groups[i].first.x0, groups[i].last.x1, roles[i]),
  ];
}

bool _isEndOfTable(String text) {
  final t = text.toLowerCase();
  return t.contains('statement summary') ||
      t.contains('closing balance :') ||
      t.contains('end of statement') ||
      t.contains('generated on');
}

/// Reads a statement from the words of a PDF: a bank account statement
/// (a table with a running balance) or a credit card statement.
ReadStatement readPdfStatement(
  List<PdfWord> words, {
  Map<String, StatementLayout> layouts = const {},
}) {
  ReadStatement? bank;
  StatementReadError? error;
  try {
    bank = _readBankPdf(words, layouts: layouts);
    // Every running balance checks out: that's a bank statement.
    if (bank.addsUp) return bank;
  } on StatementReadError catch (e) {
    error = e;
  }
  final card = readCardStatement(words);
  if (card != null &&
      (card.totalsChecked ||
          // A table whose columns you set once for that bank comes first.
          (bank == null && error?.headers == null) ||
          (bank != null && card.lines.length > bank.lines.length))) {
    return card;
  }
  if (bank != null) return bank;
  throw error!;
}

ReadStatement _readBankPdf(
  List<PdfWord> words, {
  Map<String, StatementLayout> layouts = const {},
}) {
  final lines = _lines(words);
  // The header row: the line naming the most column roles.
  _Line? header;
  List<_Column>? cols;
  var best = 0;
  for (final l in lines) {
    if (l.words.length < 3 || l.words.length > 25) continue;
    final c = _headerColumns(l);
    final roles = [for (final x in c) x.role];
    final named = roles.where((r) => r != ColumnRole.ignore).length;
    if (_usable(roles) && named > best) {
      best = named;
      header = l;
      cols = c;
    }
  }
  if (header == null || cols == null) {
    throw StatementReadError(
      'Couldn\'t find the column headings (Date, Description, Amount...). '
      'If your bank offers an Excel or CSV download, try that file.',
    );
  }
  final headerText = header.text;
  final saved = layouts[layoutSignature([for (final c in cols) c.text])];
  if (saved != null && saved.roles.length == cols.length) {
    for (var i = 0; i < cols.length; i++) {
      cols[i].role = saved.roles[i];
    }
  }
  final money = cols.where((c) => c.role.isMoney).toList();
  final dateCol = cols.firstWhere((c) => c.role == ColumnRole.date);
  final refCol = cols.where((c) => c.role == ColumnRole.reference).firstOrNull;
  final descCol = cols
      .where((c) => c.role == ColumnRole.description)
      .firstOrNull;

  // Where the header sits on each page (repeated on every page by most
  // banks). Lines above it are the page's letterhead.
  final headerTop = <int, double>{};
  for (final l in lines) {
    if (l.text == headerText) headerTop[l.page] ??= l.top;
  }

  // The longest description line, in characters: lines that long were cut
  // by the bank's fixed width.
  final textLimit =
      (refCol?.x0 ?? money.map((c) => c.x0).reduce((a, b) => a < b ? a : b)) -
      2;
  var fullLine = 1 << 20;
  {
    var longest = 0;
    for (final l in lines) {
      // Only rows that start with a date: footers aren't part of the table.
      if (parseStatementDate(l.words.first.text) == null) continue;
      final ws = l.words.where(
        (w) => w.x0 > dateCol.x1 + 2 && w.x1 < textLimit,
      );
      final n = ws.fold<int>(0, (a, w) => a + w.text.length + (a == 0 ? 0 : 1));
      if (n > longest) longest = n;
    }
    if (longest >= 20) fullLine = longest;
  }

  final rows = <_Row>[];
  _Row? current;
  double? lastBottom;
  var lastPage = -1;
  var ended = false;
  double? lastHeaderTop;
  var dateRight = dateCol.x1;
  for (final l in lines) {
    if (l.page != lastPage) {
      lastPage = l.page;
      lastBottom = null;
      ended = false;
    }
    // Pages without their own header row use the last one's position: the
    // letterhead sits above it.
    final top =
        headerTop[l.page] ?? (lastHeaderTop == null ? null : lastHeaderTop - 4);
    if (headerTop[l.page] != null) lastHeaderTop = headerTop[l.page];
    if (top != null && l.top <= top + 1) continue;
    if (_isEndOfTable(l.text)) {
      ended = true;
      continue;
    }
    final first = l.words.first;
    final date = parseStatementDate(first.text);
    final nearDate =
        (first.cx - dateCol.cx).abs() <
        (descCol == null ? 60 : (first.cx - descCol.cx).abs() + 1);
    final amounts = <(PdfWord, _Column)>[];
    final texts = <PdfWord>[];
    for (final w in l.words.skip(date != null && nearDate ? 1 : 0)) {
      final m = parseMoneyCell(w.text, strict: true);
      if (m != null && money.isNotEmpty) {
        // Money columns are aligned under their headings (right or centre).
        _Column? near;
        var d = double.infinity;
        for (final c in money) {
          final dist = [
            (w.x1 - c.x1).abs(),
            (w.cx - c.cx).abs(),
          ].reduce((a, b) => a < b ? a : b);
          if (dist < d) {
            d = dist;
            near = c;
          }
        }
        if (near != null && d < 60) {
          amounts.add((w, near));
          continue;
        }
      }
      texts.add(w);
    }
    if (date != null && nearDate && amounts.isNotEmpty) {
      if (first.x1 > dateRight) dateRight = first.x1;
      current = _Row(date)..lastPage = l.page;
      rows.add(current);
      for (final (w, c) in amounts) {
        current.money.add((w.text, c.role));
      }
      _placeText(current, texts, refCol, fullLine);
      lastBottom = l.bottom;
      continue;
    }
    // A wrapped description line belongs to the row above it: it starts
    // right of the date column and follows closely. Letterheads and
    // footers start further left, or further away.
    if (current != null && amounts.isEmpty && date == null && !ended) {
      final h = l.bottom - l.top;
      final inColumn = l.words.first.x0 > dateRight + 1;
      final close =
          lastBottom == null || l.top - lastBottom < (h * 6).clamp(20, 45);
      if (close && inColumn) {
        _placeText(current, texts, refCol, fullLine);
        current.lastPage = l.page;
        lastBottom = l.bottom;
      } else if (lastBottom != null) {
        ended = true;
      }
    }
  }
  final firstPage = lines.first.page;
  return _finish(
    head: readStatementHeader([
      for (final l in lines)
        if (l.page == firstPage &&
            l.top < (headerTop[firstPage] ?? double.infinity))
          l.text,
    ]),
    rows,
    [for (final c in cols) c.text],
    [for (final c in cols) c.role],
  );
}

void _placeText(_Row row, List<PdfWord> words, _Column? refCol, int fullLine) {
  var firstOnLine = true;
  var lineChars = 0;
  for (final w in words) {
    if (refCol != null && w.x0 >= refCol.x0 - 8 && w.x0 <= refCol.x1 + 40) {
      if (parseStatementDate(w.text) != null) continue; // value date
      row.ref.add(w.text);
    } else {
      if (parseStatementDate(w.text) != null && row.desc.isEmpty) continue;
      // Banks wrap long narrations at a fixed width, mid-word: a line that
      // was full continues without a space.
      if (firstOnLine && row.desc.isNotEmpty && row.lastLineChars >= fullLine) {
        row.desc[row.desc.length - 1] += w.text;
      } else {
        row.desc.add(w.text);
      }
      lineChars += (lineChars == 0 ? 0 : 1) + w.text.length;
      firstOnLine = false;
    }
  }
  if (!firstOnLine) row.lastLineChars = lineChars;
}

class _Row {
  _Row(this.date);
  final DateTime date;
  final money = <(String, ColumnRole)>[];
  final desc = <String>[];
  final ref = <String>[];
  int lastPage = 0;
  int lastLineChars = 0;
}

/// Turns raw rows into lines, working out money in or out and checking the
/// running balance.
ReadStatement _finish(
  List<_Row> rows,
  List<String> headers,
  List<ColumnRole> roles, {
  ({String? holder, String? accountNumber}) head = (
    holder: null,
    accountNumber: null,
  ),
}) {
  final lines = <StatementLine>[];
  final warnings = <String>[];
  Paise? prevBal;
  var checked = 0;
  final broken = <int>[];
  for (final r in rows) {
    Paise? debit, credit, amount, bal;
    String? side;
    for (final (text, role) in r.money) {
      final m = parseMoneyCell(text);
      if (m == null) continue;
      switch (role) {
        case ColumnRole.debit:
          debit = m.value.abs();
        case ColumnRole.credit:
          credit = m.value.abs();
        case ColumnRole.amount:
          amount = m.value;
          side = m.side ?? side;
        case ColumnRole.balance:
          bal = m.side == 'dr' ? -m.value.abs() : m.value;
        default:
      }
    }
    for (final (text, role) in r.money) {
      if (role == ColumnRole.drCr) side = text.trim().toLowerCase();
    }
    Paise? signed;
    if (debit != null && debit != 0) signed = -debit;
    if (credit != null && credit != 0) signed = (signed ?? 0) + credit;
    if (signed == null && amount != null) {
      if (side != null && side.startsWith('d')) {
        signed = -amount.abs();
      } else if (side != null && side.startsWith('c')) {
        signed = amount.abs();
      } else if (amount < 0) {
        signed = amount;
      } else if (bal != null && prevBal != null) {
        // No side printed: the balance says which way it went.
        signed = bal - prevBal == -amount ? -amount : amount;
      } else {
        signed = -amount; // most rows are spends; the balance check flags it
      }
    }
    if (signed == null) continue;
    if (bal != null && prevBal != null) {
      checked++;
      if (prevBal + signed != bal) broken.add(lines.length);
    }
    if (bal != null) prevBal = bal;
    lines.add(
      StatementLine(
        index: lines.length,
        date: r.date,
        narration: r.desc.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim(),
        amount: signed,
        balance: bal,
        reference: r.ref.isEmpty ? null : r.ref.join(''),
      ),
    );
  }
  if (lines.isEmpty) warnings.add('No transactions found under the headings.');
  if (!roles.contains(ColumnRole.balance)) {
    warnings.add(
      'This statement has no balance column, so Nectar can\'t check that '
      'it read every row correctly.',
    );
  }
  return ReadStatement(
    lines: lines,
    headers: headers,
    roles: roles,
    balanceRowsChecked: checked,
    brokenRows: broken,
    warnings: warnings,
    holder: head.holder,
    accountNumber: head.accountNumber,
  );
}

/// Finds the account holder and number in the lines above the table.
({String? holder, String? accountNumber}) readStatementHeader(
  List<String> texts,
) {
  String? holder;
  String? number;
  final nameRe = RegExp(
    r'^(?:MR|MRS|MS|MISS|DR|M/S)\.?\s+([A-Z][A-Z .]{3,60})$',
    caseSensitive: false,
  );
  final numRe = RegExp(
    r'(?:account|a/c|acct)\.?\s*(?:no|number|num)\.?\s*[:.]?\s*([0-9Xx*]{6,20})',
    caseSensitive: false,
  );
  for (final raw in texts) {
    final t = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    holder ??= nameRe.firstMatch(t)?.group(1)?.trim();
    number ??= numRe.firstMatch(t)?.group(1);
  }
  // The name printed twice side by side ("BILAL KHAN BILAL KHAN").
  final parts = holder?.split(' ') ?? const <String>[];
  if (parts.length.isEven && parts.length >= 2) {
    final half = parts.length ~/ 2;
    final a = parts.take(half).join(' '), b = parts.skip(half).join(' ');
    if (a.toLowerCase() == b.toLowerCase()) holder = a;
  }
  return (holder: holder, accountNumber: number);
}

// ------------------------------------------------ Excel and CSV statements

/// Reads a statement from table rows (Excel or CSV cells as text).
ReadStatement readTableStatement(
  List<List<String>> rows, {
  Map<String, StatementLayout> layouts = const {},
}) {
  var headerAt = -1;
  List<ColumnRole>? roles;
  var best = 0;
  List<String>? bestGuess;
  for (var i = 0; i < rows.length && i < 60; i++) {
    final cells = [for (final c in rows[i]) c.trim()];
    if (cells.where((c) => c.isNotEmpty).length < 2) continue;
    final saved = layouts[layoutSignature(cells)];
    if (saved != null && saved.roles.length == cells.length) {
      headerAt = i;
      roles = saved.roles;
      break;
    }
    final r = rolesForHeadings(cells);
    final named = r.where((x) => x != ColumnRole.ignore).length;
    if (named > best) {
      best = named;
      bestGuess = cells;
      if (_usable(r)) {
        headerAt = i;
        roles = r;
      }
    }
  }
  if (roles == null) {
    throw StatementReadError(
      'Couldn\'t tell which column is which. Set the columns once and '
      'Nectar will remember them for this bank.',
      headers: bestGuess,
      roles: bestGuess == null ? null : rolesForHeadings(bestGuess),
    );
  }
  final headers = [for (final c in rows[headerAt]) c.trim()];
  final out = <_Row>[];
  _Row? current;
  for (final row in rows.skip(headerAt + 1)) {
    String cell(int i) => i < row.length ? row[i].trim() : '';
    final di = roles.indexOf(ColumnRole.date);
    final date = parseStatementDate(cell(di));
    final money = <(String, ColumnRole)>[];
    for (var i = 0; i < roles.length; i++) {
      if (roles[i].isMoney || roles[i] == ColumnRole.drCr) {
        if (cell(i).isNotEmpty) money.add((cell(i), roles[i]));
      }
    }
    final hasMoney = money.any(
      (m) => m.$2 != ColumnRole.drCr && parseMoneyCell(m.$1) != null,
    );
    if (date != null && hasMoney) {
      current = _Row(date)..money.addAll(money);
      out.add(current);
      for (var i = 0; i < roles.length; i++) {
        if (roles[i] == ColumnRole.description && cell(i).isNotEmpty) {
          current.desc.add(cell(i));
        }
        if (roles[i] == ColumnRole.reference && cell(i).isNotEmpty) {
          current.ref.add(cell(i));
        }
      }
    } else if (current != null && date == null && !hasMoney) {
      final di2 = roles.indexOf(ColumnRole.description);
      if (di2 >= 0 && cell(di2).isNotEmpty) {
        if (_isEndOfTable(cell(di2))) break;
        current.desc.add(cell(di2));
      }
    } else if (date == null && out.isNotEmpty) {
      final joined = row.join(' ');
      if (_isEndOfTable(joined)) break;
    }
  }
  return _finish(
    out,
    headers,
    roles,
    head: readStatementHeader([
      for (final r in rows.take(headerAt))
        r.where((c) => c.trim().isNotEmpty).join(' '),
      for (final r in rows.take(headerAt))
        for (final c in r) c,
    ]),
  );
}

/// Splits CSV text into rows (quotes and commas inside quotes handled).
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',' || c == '\t') {
      row.add(cell.toString());
      cell.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}

// ------------------------------------------------------ narration words

const _noise = {
  'upi',
  'imps',
  'neft',
  'neft dr',
  'neft cr',
  'rtgs',
  'rtgs dr',
  'rtgs cr',
  'ach d',
  'ach c',
  'ft',
  'mb',
  'netbank, mum',
  'netbank',
  'mum',
  'imps p2p',
  'p2p',
  'a2aint01',
  'payment from phone',
  'payment from',
  'payment fro m phone',
  'pay',
  'upiintent',
  'upi intent',
  'no remarks',
  'sent using paytm u',
  'autopay',
  'upi-autopay',
  'transfer',
  'execution test',
  'notification for e',
  'notifica tion for e',
};

/// A short readable description from a bank's narration:
/// "UPI-IYERS CAFE-MAB.0373@AXISBANK-UTIB0000100-0298...-COFFEE"
/// becomes "Iyers Cafe - coffee".
String cleanNarration(String narration) {
  bool junkWord(String w) {
    final c = w.replaceAll(RegExp(r'[^A-Za-z0-9*]'), '');
    if (c.isEmpty) return true;
    if (w.contains('@')) return true;
    if (RegExp(r'[x*]{4,}', caseSensitive: false).hasMatch(c)) return true;
    final digits = c.replaceAll(RegExp(r'[^0-9]'), '').length;
    if (digits >= 4 && digits / c.length > 0.4) return true;
    if (RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(c)) return true; // IFSC
    return false;
  }

  final parts = narration
      .replaceAll(RegExp(r'\s*[-/#]\s*'), '-')
      .split('-')
      .map(
        (p) =>
            p.trim().split(RegExp(r'\s+')).where((w) => !junkWord(w)).join(' '),
      )
      .toList();
  final keep = <String>[];
  for (var p in parts) {
    p = p.replaceFirst(
      RegExp(
        r'^(upi|imps|neft dr|neft cr|neft|rtgs dr|rtgs cr|rtgs|ach d|ach c|ft|mb|autopay)\b\s*',
        caseSensitive: false,
      ),
      '',
    );
    final low = p.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (low.isEmpty || low.length < 2 || _noise.contains(low)) continue;
    keep.add(p.trim());
  }
  String title(String s) => s
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
      .join(' ');
  if (keep.isEmpty) {
    final words = narration
        .split(RegExp(r'[\s-]+'))
        .where((w) => !junkWord(w))
        .take(3);
    return title(words.join(' ')).trim();
  }
  final name = title(keep.first);
  final rest = keep.length > 1 ? keep.last.toLowerCase() : '';
  final out = rest.isEmpty || rest == keep.first.toLowerCase()
      ? name
      : '$name - $rest';
  return out.length > 70 ? out.substring(0, 70).trim() : out;
}

// ------------------------------------------------ credit card statements

/// Rupee signs some banks print as letters in their PDFs: "C10.00",
/// "r1,126.00", "`".
final _glyph = RegExp(r'^[Cr`₹](?=[0-9])');
final _time = RegExp(r'^\|?\d{1,2}:\d{2}(?::\d{2})?$');

Paise? _cardMoney(String raw) {
  final m = parseMoneyCell(raw.replaceFirst(_glyph, ''), strict: true);
  return m?.value;
}

class _CardToken {
  _CardToken(this.index, this.value, this.credit, this.x1);
  final int index;
  final Paise value;
  final bool credit;
  final double x1;
}

class _CardRow {
  _CardRow(this.line, this.date, this.descFrom, this.tokens);
  final _Line line;
  final DateTime date;
  final int descFrom;
  final List<_CardToken> tokens;
  _CardToken? picked;

  /// Where the description stops: a wide gap starts the next column (a
  /// category or reward points, on some banks).
  late int descTo;
  final before = <String>[];
  final extra = <String>[];
}

/// Reads a credit card statement: rows like "21/10/2026  UBER INDIA ...
/// 150.55 DR", "01 Dec 26  PAYMENT RECEIVED  53,304.00 C" or
/// "14/11/2026| 00:11  UPI-CAFE  + C 45,072.00". Purchases come out
/// negative, payments and refunds positive. Null when there are no such
/// rows.
ReadStatement? readCardStatement(List<PdfWord> words) {
  final lines = _lines(words);
  final rows = <_CardRow>[];
  for (final l in lines) {
    final ws = l.words;
    DateTime? date;
    var k = 0;
    for (var n = 1; n <= 3 && n <= ws.length; n++) {
      final t = ws.take(n).map((w) => w.text).join(' ').replaceAll('|', '');
      final d = parseStatementDate(t.trim());
      if (d != null) {
        date = d;
        k = n;
      }
    }
    if (date == null) continue;
    var i = k;
    if (i < ws.length && _time.hasMatch(ws[i].text)) i++;
    final tokens = <_CardToken>[];
    for (var j = i; j < ws.length; j++) {
      final v = _cardMoney(ws[j].text);
      if (v == null) continue;
      final next = j + 1 < ws.length ? ws[j + 1].text.toLowerCase() : '';
      final raw = ws[j].text.toLowerCase();
      var credit = raw.endsWith('cr') || next == 'cr' || next == 'c';
      for (var b = j - 1; b >= i && b >= j - 2; b--) {
        if (ws[b].text == '+') credit = true;
      }
      if (raw.endsWith('dr') || next == 'dr' || next == 'd') credit = false;
      tokens.add(_CardToken(j, v.abs(), credit || v < 0, ws[j].x1));
    }
    if (tokens.isEmpty) continue;
    rows.add(_CardRow(l, date, i, tokens));
  }
  if (rows.isEmpty) return null;

  // The amount column: where most rows have a money value (a summary box
  // beside some rows doesn't count).
  final votes = <int, int>{};
  for (final r in rows) {
    for (final t in {for (final t in r.tokens) (t.x1 / 12).round()}) {
      votes[t] = (votes[t] ?? 0) + 1;
    }
  }
  final col = votes.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  for (final r in rows) {
    r.picked = r.tokens
        .where((t) => ((t.x1 / 12).round() - col).abs() <= 1)
        .firstOrNull;
  }
  final kept = rows.where((r) => r.picked != null).toList();
  if (kept.isEmpty) return null;

  // Dates far from the rest (a due date next to a summary figure) aren't
  // transactions.
  final days = [for (final r in kept) r.date.millisecondsSinceEpoch]..sort();
  final mid = DateTime.fromMillisecondsSinceEpoch(
    days[days.length ~/ 2],
    isUtc: true,
  );
  kept.removeWhere((r) => r.date.difference(mid).inDays.abs() > 62);

  // A description printed on lines just above or below the row's own
  // line (wrapped text beside a vertically centred date and amount).
  final rowLines = {for (final r in rows) r.line};
  for (final r in kept) {
    final ws = r.line.words;
    if (r.descFrom >= r.picked!.index) {
      // Nothing on the row's own line: it's all on the lines around it.
      r.descTo = r.descFrom;
      continue;
    }
    var to = r.descFrom;
    while (to + 1 < r.picked!.index &&
        ws[to + 1].x0 - ws[to].x1 <= 30 &&
        ws[to + 1].text != '+') {
      to++;
    }
    r.descTo = to + 1;
  }
  for (final r in kept) {
    final h = r.line.bottom - r.line.top;
    final left = r.descFrom > 0 ? r.line.words[r.descFrom - 1].x1 : 0.0;
    final right = r.descTo > r.descFrom
        ? math.min(
            r.line.words[r.picked!.index].x0,
            r.line.words[r.descTo - 1].x1 + 30,
          )
        : r.line.words[r.picked!.index].x0;
    for (final other in lines) {
      if (other.page != r.line.page || rowLines.contains(other)) continue;
      final gapAbove = r.line.top - other.bottom;
      final gapBelow = other.top - r.line.bottom;
      if (gapAbove > h * 0.4 || gapBelow > h * 0.4) continue;
      if (other.top > r.line.bottom + h || other.bottom < r.line.top - h) {
        continue;
      }
      final ws = other.words.where((w) => w.x0 >= left && w.x1 <= right);
      if (ws.isEmpty || ws.any((w) => _cardMoney(w.text) != null)) continue;
      final t = ws.map((w) => w.text).join(' ');
      if (other.top < r.line.top) {
        r.before.add(t);
      } else {
        r.extra.add(t);
      }
    }
  }

  final out = <StatementLine>[];
  for (var n = 0; n < kept.length; n++) {
    final r = kept[n];
    final p = r.picked!;
    final desc = [
      ...r.before,
      r.line.words
          .sublist(r.descFrom, r.descTo)
          .map((w) => w.text)
          // Rupee signs, "+" for a credit, and a bank's "Convert to EMI"
          // button aren't part of what it was.
          .where(
            (t) =>
                t != '+' && t != 'Convert' && !RegExp(r'^[Cr`₹]$').hasMatch(t),
          )
          .join(' '),
      ...r.extra,
    ].join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (!RegExp(r'[A-Za-z]{2,}').hasMatch(desc)) continue;
    out.add(
      StatementLine(
        index: out.length,
        date: r.date,
        narration: desc,
        amount: p.credit ? p.value : -p.value,
      ),
    );
  }

  // In date order, as you'd read them.
  final sorted = [...out]..sort((a, b) => a.date.compareTo(b.date));
  out
    ..clear()
    ..addAll([
      for (var n = 0; n < sorted.length; n++)
        StatementLine(
          index: n,
          date: sorted[n].date,
          narration: sorted[n].narration,
          amount: sorted[n].amount,
        ),
    ]);

  // The statement's own totals: purchases and payments printed somewhere
  // other than on the rows themselves.
  final debit = out.fold<Paise>(0, (a, l) => l.amount < 0 ? a - l.amount : a);
  final credit = out.fold<Paise>(0, (a, l) => l.amount > 0 ? a + l.amount : a);
  final printed = <Paise, int>{};
  for (final w in words) {
    final v = _cardMoney(w.text);
    if (v != null) printed[v.abs()] = (printed[v.abs()] ?? 0) + 1;
  }
  final onRows = <Paise, int>{};
  for (final r in kept) {
    onRows[r.picked!.value] = (onRows[r.picked!.value] ?? 0) + 1;
  }
  bool shown(Paise v) => v == 0 || (printed[v] ?? 0) > (onRows[v] ?? 0);
  final checked =
      out.isNotEmpty &&
      (debit > 0 || credit > 0) &&
      shown(debit) &&
      shown(credit);

  // Card number: "XX7913", "4147XXXXXXXX3144", "653029XXXXXX2485".
  final text = [for (final l in lines) l.text];
  String? number;
  String? holder;
  for (final t in text) {
    number ??= RegExp(r'[0-9]{0,6}[Xx*]{2,}[\s-]?[Xx*]*[\s-]?([0-9]{4})\b')
        .firstMatch(t)
        ?.group(0);
  }
  holder = readStatementHeader(text).holder;
  return ReadStatement(
    lines: out,
    headers: const ['Date', 'Details', 'Amount'],
    roles: const [ColumnRole.date, ColumnRole.description, ColumnRole.amount],
    warnings: [
      if (!checked)
        'Nectar couldn\'t find the statement\'s own totals to check these '
            'rows against. Look over the list before using it.',
    ],
    holder: holder,
    accountNumber: number,
    isCard: true,
    totalsChecked: checked,
  );
}
