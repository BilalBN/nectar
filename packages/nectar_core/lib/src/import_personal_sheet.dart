import 'package:excel/excel.dart';

import 'ids.dart';
import 'model.dart';
import 'money.dart';
import 'validate.dart';

/// A row that could not be imported, kept for Needs review.
class RowProblem {
  RowProblem(this.ref, this.issues, this.raw);
  final String ref;
  final List<Issue> issues;
  final RawEntry raw;

  @override
  String toString() => '$ref: ${issues.join('; ')}';
}

class PersonalSheetImport {
  PersonalSheetImport({
    required this.startDate,
    required this.accounts,
    required this.parties,
    required this.txns,
    required this.recurring,
    required this.categories,
    required this.entities,
    required this.monthlyLimit,
    required this.problems,
  });

  final DateTime startDate;
  final List<Account> accounts;
  final List<Party> parties;
  final List<Txn> txns;
  final List<Recurring> recurring;
  final List<Category> categories;
  final List<String> entities;
  final Paise? monthlyLimit;
  final List<RowProblem> problems;

  /// Reads the Personal Finance workbook (.xlsx) with tabs Accounts, Log,
  /// Dues, Plan and Lists. Formula cells are ignored: Nectar recalculates.
  static PersonalSheetImport fromXlsx(List<int> bytes) {
    final book = Excel.decodeBytes(bytes);
    _Grid tab(String name) {
      final t = book.tables[name];
      if (t == null) throw FormatException('The workbook has no "$name" tab');
      return _Grid(name, t.rows);
    }

    // ---- Accounts ----
    final acc = tab('Accounts');
    final startDate =
        _date(_cell(acc, 0, 1)) ??
        (throw const FormatException('Accounts!B1 must hold the start date'));
    final headerRow = _findRow(acc, 0, 'Account');
    final accounts = <Account>[];
    for (var r = headerRow + 1; r < acc.maxRows; r++) {
      final name = _str(_cell(acc, r, 0));
      if (name == null) break;
      if (name == 'Money Held' || name == 'Card Outstanding') break;
      final kind = AccountKind.fromLabel(_str(_cell(acc, r, 1)));
      if (_str(_cell(acc, r, 1))?.contains(',') ?? false) continue;
      accounts.add(
        Account(
          id: slugId('acc', name),
          name: name,
          kind: kind,
          openingBalance: rupeesToPaise(_num(_cell(acc, r, 2)) ?? 0),
          cardLimit: _optPaise(_num(_cell(acc, r, 9))),
          statementDay: _num(_cell(acc, r, 10))?.toInt(),
          dueDay: _num(_cell(acc, r, 11))?.toInt(),
        ),
      );
    }
    Account? accountByName(String? n) {
      if (n == null) return null;
      for (final a in accounts) {
        if (a.answersTo(n)) return a;
      }
      return null;
    }

    // ---- Dues (parties) ----
    final dues = tab('Dues');
    final parties = <Party>[];
    for (var r = 1; r < dues.maxRows; r++) {
      final name = _str(_cell(dues, r, 0));
      if (name == null) continue;
      // The sheet's own total rows sit at the bottom of this column.
      if (const {
        'others owe me',
        'i owe others',
      }.contains(normalizeName(name))) {
        continue;
      }
      parties.add(
        Party(
          id: slugId('party', name),
          name: name.trim(),
          kind: PartyKind.fromLabel(_str(_cell(dues, r, 1))),
          linkedAccountId: accountByName(_str(_cell(dues, r, 2)))?.id,
          openingTheyOwe: rupeesToPaise(_num(_cell(dues, r, 3)) ?? 0),
          openingIOwe: rupeesToPaise(_num(_cell(dues, r, 4)) ?? 0),
          notes: _str(_cell(dues, r, 12)),
        ),
      );
    }
    Party? partyByName(String? n) {
      if (n == null) return null;
      for (final p in parties) {
        if (normalizeName(p.name) == normalizeName(n)) return p;
      }
      return null;
    }

    // ---- Lists ----
    final lists = tab('Lists');
    final categoryNames = <String>[];
    final entities = <String>[];
    for (var r = 1; r < lists.maxRows; r++) {
      final e = _str(_cell(lists, r, 1));
      final c = _str(_cell(lists, r, 2));
      if (e != null) entities.add(e);
      if (c != null) categoryNames.add(c);
    }

    // ---- Plan (limits + recurring) ----
    final plan = tab('Plan');
    final monthlyLimit = _optPaise(_num(_cell(plan, 0, 1)));
    final limits = <String, Paise>{};
    final recurring = <Recurring>[];
    final planHeader = _findRow(plan, 0, 'Category');
    for (var r = planHeader + 1; r < plan.maxRows; r++) {
      final cat = _str(_cell(plan, r, 0));
      final lim = _num(_cell(plan, r, 1));
      if (cat != null && lim != null) limits[cat] = rupeesToPaise(lim);
      final rname = _str(_cell(plan, r, 3));
      final match = _str(_cell(plan, r, 4));
      final amount = _num(_cell(plan, r, 5));
      final day = _num(_cell(plan, r, 6));
      final account = accountByName(_str(_cell(plan, r, 7)));
      final type = TxnType.fromLabel(_str(_cell(plan, r, 8)));
      if (rname == null || match == null || amount == null || account == null) {
        continue;
      }
      recurring.add(
        Recurring(
          id: slugId('rec', rname),
          name: rname,
          matchWords: [match],
          amount: rupeesToPaise(amount),
          dayOfMonth: day?.toInt() ?? 1,
          accountId: account.id,
          type: type ?? TxnType.expense,
          category: _str(_cell(plan, r, 9)),
          entity: _str(_cell(plan, r, 10)),
        ),
      );
    }
    final categories = [
      for (final c in categoryNames) Category(c, monthlyLimit: limits[c]),
    ];

    // ---- Log ----
    final log = tab('Log');
    final txns = <Txn>[];
    final problems = <RowProblem>[];
    for (var r = 1; r < log.maxRows; r++) {
      final row = List.generate(11, (c) => _cell(log, r, c));
      if (row.every((v) => v == null || _str(v) == null && _num(v) == null)) {
        continue;
      }
      final raw = RawEntry(
        date: _date(row[0]),
        type: _str(row[1]),
        description: _str(row[2]),
        amount: _num(row[3]),
        account: _str(row[4]),
        category: _str(row[5]),
        entity: _str(row[6]),
        claim: _str(row[7]),
        party: _str(row[8]),
        toAccount: _str(row[9]),
        notes: _str(row[10]),
        ref: 'Log!${r + 1}',
      );
      final issues = validateEntry(
        raw,
        accounts: accounts,
        parties: parties,
        categories: categoryNames,
      );
      if (issues.isNotEmpty) {
        problems.add(RowProblem(raw.ref!, issues, raw));
        continue;
      }
      txns.add(
        Txn(
          id: newId(),
          date: dateOnly(raw.date!),
          type: TxnType.fromLabel(raw.type)!,
          amount: rupeesToPaise(raw.amount!),
          accountId: accountByName(raw.account)!.id,
          toAccountId: accountByName(raw.toAccount)?.id,
          description: raw.description?.trim() ?? '',
          category: raw.category,
          entity: raw.entity,
          claim: Claim.fromLabel(raw.claim),
          partyId: partyByName(raw.party)?.id,
          notes: raw.notes,
          source: TxnSource.import,
          sheetRef: raw.ref,
        ),
      );
    }

    return PersonalSheetImport(
      startDate: dateOnly(startDate),
      accounts: accounts,
      parties: parties,
      txns: txns,
      recurring: recurring,
      categories: categories,
      entities: entities,
      monthlyLimit: monthlyLimit,
      problems: problems,
    );
  }
}

// ---- cell helpers ----

/// A tab's rows, read once (the excel package rebuilds them on every call).
class _Grid {
  _Grid(this.name, this.rows);
  final String name;
  final List<List<Data?>> rows;
  int get maxRows => rows.length;
}

CellValue? _cell(_Grid s, int row, int col) {
  if (row >= s.maxRows) return null;
  final r = s.rows[row];
  if (col >= r.length) return null;
  return r[col]?.value;
}

int _findRow(_Grid s, int col, String text) {
  for (var r = 0; r < s.maxRows; r++) {
    if (_str(_cell(s, r, col)) == text) return r;
  }
  throw FormatException('Could not find "$text" in ${s.name}');
}

String? _str(CellValue? v) {
  if (v == null || v is FormulaCellValue) return null;
  final s = switch (v) {
    TextCellValue() => v.value.toString(),
    IntCellValue() => v.value.toString(),
    DoubleCellValue() => v.value.toString(),
    _ => v.toString(),
  };
  return s.trim().isEmpty ? null : s;
}

num? _num(CellValue? v) => switch (v) {
  IntCellValue() => v.value,
  DoubleCellValue() => v.value,
  TextCellValue() => evaluateArithmetic(v.value.toString()),
  // Typed sums like "=240+390" are worked out; other formulas are skipped.
  FormulaCellValue() => evaluateArithmetic(v.formula),
  _ => null,
};

DateTime? _date(CellValue? v) => switch (v) {
  DateCellValue() => DateTime.utc(v.year, v.month, v.day),
  DateTimeCellValue() => DateTime.utc(v.year, v.month, v.day),
  _ => null,
};

Paise? _optPaise(num? n) => n == null ? null : rupeesToPaise(n);
