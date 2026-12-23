// The Personal Finance sheet's Plan tab: two tables side by side under one
// heading row, and the monthly limit above them.
//
//   A1 Monthly Limit | B1 60000
//   A3 Category | Limit | (C: Limit ID) | D Recurring Payment | Match Word |
//      Amount | Day | Account | Type | Category | Entity | Status | Last
//      Logged | (N: Nectar ID)
//
// Status and Last Logged are your formulas: Nectar never writes them.
import '../book.dart';
import '../ids.dart';
import '../model.dart';
import '../money.dart';
import 'plan.dart';
import 'values.dart';

/// Category limits (columns A-B) and the monthly limit (B1).
class LimitsAdapter extends TabAdapter {
  LimitsAdapter(this.book);
  final NectarBook book;

  static const monthlyLabel = 'Monthly Limit';

  @override
  String get tab => 'Plan';
  @override
  String get key => 'Plan limits';
  @override
  bool get optional => true;
  @override
  String? get fromHeader => 'Category';
  @override
  String? get toHeader => 'Limit';
  @override
  String get idColumn => 'Limit ID';

  @override
  List<String> get inputs => const ['Category', 'Limit'];

  @override
  bool skip(Cells c) => _isTotal(cellText(c['Category']));

  @override
  Map<String, Object> records() => {
    for (final c in book.categories)
      if (c.monthlyLimit != null) 'limit:${c.name}': c,
  };

  @override
  Cells toCells(Object record) {
    final c = record as Category;
    return {'Category': c.name, 'Limit': c.monthlyLimit! / 100};
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final name = cellText(c['Category']);
    final limit = cellNum(c['Limit']);
    if (name == null) return Parsed.bad(['No category']);
    if (limit == null || limit < 0) {
      return Parsed.bad(['The limit for "$name" isn\'t a number']);
    }
    final known = book.categories
        .where((x) => normalizeName(x.name) == normalizeName(name))
        .firstOrNull;
    return Parsed(
      Category(known?.name ?? name.trim(), monthlyLimit: rupeesToPaise(limit)),
    );
  }

  @override
  String describe(Cells c) {
    final n = cellNum(c['Limit']);
    return [
      'Limit',
      cellText(c['Category']) ?? '',
      if (n != null) formatInr(rupeesToPaise(n)),
    ].where((x) => x.isNotEmpty).join(' · ');
  }

  @override
  Map<String, Object?> fixedValues() => {
    monthlyLabel: book.monthlyLimit == null ? null : book.monthlyLimit! / 100,
  };

  @override
  Parsed parseFixed(String label, Object? value) {
    if (cellText(value) == null) return Parsed(FixedValue(label, null));
    final n = cellNum(value);
    if (n == null || n < 0) {
      return Parsed.bad(['The monthly limit isn\'t a number']);
    }
    return Parsed(FixedValue(label, rupeesToPaise(n)));
  }
}

/// Recurring payments (columns D onwards).
class RecurringAdapter extends TabAdapter {
  RecurringAdapter(this.book);
  final NectarBook book;

  @override
  String get tab => 'Plan';
  @override
  String get key => 'Plan recurring';
  @override
  bool get optional => true;
  @override
  String? get fromHeader => 'Recurring Payment';

  @override
  List<String> get inputs => const [
    'Recurring Payment',
    'Match Word',
    'Amount',
    'Day',
    'Account',
    'Type',
    'Category',
    'Entity',
  ];

  @override
  Map<String, Object> records() => {for (final r in book.recurring) r.id: r};

  /// "Expected Total" under the list (its sum is yours).
  @override
  bool skip(Cells c) => _isTotal(cellText(c['Recurring Payment']));

  String? _account(String id) =>
      book.accounts.where((a) => a.id == id).firstOrNull?.name;

  @override
  Cells toCells(Object record) {
    final r = record as Recurring;
    return {
      'Recurring Payment': r.name,
      'Match Word': r.matchWords.isEmpty ? null : r.matchWords.join(', '),
      'Amount': r.amount / 100,
      'Day': r.dayOfMonth,
      'Account': _account(r.accountId),
      'Type': r.type.label,
      'Category': r.category,
      'Entity': r.entity,
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final issues = <String>[];
    final name = cellText(c['Recurring Payment']);
    final amount = cellNum(c['Amount']);
    final day = cellNum(c['Day']);
    final accountName = cellText(c['Account']);
    final account = accountName == null
        ? null
        : book.accounts.where((a) => a.answersTo(accountName)).firstOrNull;
    final type = TxnType.fromLabel(cellText(c['Type']));
    final category = cellText(c['Category']);
    final entity = cellText(c['Entity']);
    if (name == null) issues.add('No name');
    if (amount == null || amount <= 0) issues.add('No amount');
    if (day != null && (day < 1 || day > 31)) {
      issues.add('Day should be 1 to 31');
    }
    if (account == null) {
      issues.add(
        accountName == null ? 'No account' : 'No account called "$accountName"',
      );
    }
    if (cellText(c['Type']) != null && type == null) {
      issues.add('Type "${cellText(c['Type'])}" isn\'t one Nectar knows');
    }
    if (category != null &&
        !book.categories.any(
          (x) => normalizeName(x.name) == normalizeName(category),
        )) {
      issues.add('No category called "$category"');
    }
    if (entity != null && !book.entities.contains(entity)) {
      issues.add('No entity called "$entity"');
    }
    if (issues.isNotEmpty) return Parsed.bad(issues);
    final old = id == null
        ? null
        : book.recurring.where((r) => r.id == id).firstOrNull;
    return Parsed(
      Recurring(
        id: id ?? newId(),
        name: name!,
        matchWords: [
          for (final w in (cellText(c['Match Word']) ?? '').split(','))
            if (w.trim().isNotEmpty) w.trim(),
        ],
        amount: rupeesToPaise(amount!),
        dayOfMonth: day?.toInt() ?? 1,
        accountId: account!.id,
        type: type ?? TxnType.expense,
        category: category == null
            ? null
            : book.categories
                  .firstWhere(
                    (x) => normalizeName(x.name) == normalizeName(category),
                  )
                  .name,
        entity: entity,
        partyId: old?.partyId,
        paused: old?.paused ?? false,
      ),
    );
  }

  @override
  String? matchKey(Cells c) {
    final n = cellText(c['Recurring Payment']);
    return n == null ? null : normalizeName(n);
  }

  @override
  String describe(Cells c) {
    final a = cellNum(c['Amount']);
    final d = cellNum(c['Day']);
    return [
      cellText(c['Recurring Payment']) ?? '',
      if (a != null) formatInr(rupeesToPaise(a)),
      if (d != null) 'day ${d.toInt()}',
      cellText(c['Account']) ?? '',
    ].where((x) => x.isNotEmpty).join(' · ');
  }
}

bool _isTotal(String? s) =>
    s != null && RegExp(r'\btotal\b', caseSensitive: false).hasMatch(s);
