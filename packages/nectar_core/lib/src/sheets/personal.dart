// The Personal Finance sheet's Log tab: one row per ledger entry.
import '../book.dart';
import '../ids.dart';
import '../model.dart';
import '../money.dart';
import '../validate.dart';
import 'plan.dart';
import 'values.dart';

class LogAdapter extends TabAdapter {
  LogAdapter(this.book, {this.bill});
  final NectarBook book;

  /// What the "Bill" column shows for an entry (a link to its bill). No
  /// Bill column without it.
  final Object? Function(Txn t)? bill;

  @override
  List<String> get outputs => bill == null ? const [] : const ['Bill'];

  @override
  String get tab => 'Log';

  @override
  List<String> get inputs => const [
    'Date',
    'Type',
    'Description',
    'Amount',
    'Account',
    'Category',
    'Entity',
    'Reimbursable',
    'Party',
    'To Account',
    'Notes',
  ];

  @override
  Set<String> get dateHeaders => const {'Date'};

  @override
  Map<String, Object> records() => {for (final t in book.txns) t.id: t};

  String? _account(String? id) => id == null
      ? null
      : book.accounts.where((a) => a.id == id).firstOrNull?.name;

  @override
  Cells toCells(Object record) {
    final t = record as Txn;
    return {
      'Date': t.date,
      'Type': t.type.label,
      'Description': t.description,
      'Amount': t.amount / 100,
      'Account': _account(t.accountId),
      'Category': t.category,
      'Entity': t.entity,
      'Reimbursable': t.claim == Claim.none ? null : t.claim.label,
      'Party': t.partyId == null
          ? null
          : book.parties.where((p) => p.id == t.partyId).firstOrNull?.name,
      'To Account': _account(t.toAccountId),
      'Notes': t.notes,
      if (bill != null) 'Bill': bill!(t),
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final raw = RawEntry(
      date: cellDate(c['Date']),
      type: cellText(c['Type']),
      description: cellText(c['Description']),
      amount: cellNum(c['Amount']),
      account: cellText(c['Account']),
      category: cellText(c['Category']),
      entity: cellText(c['Entity']),
      claim: cellText(c['Reimbursable']),
      party: cellText(c['Party']),
      toAccount: cellText(c['To Account']),
      notes: cellText(c['Notes']),
    );
    final issues = validateEntry(
      raw,
      accounts: book.accounts,
      parties: book.parties,
      categories: [for (final c in book.categories) c.name],
    );
    if (issues.isNotEmpty) {
      return Parsed.bad([for (final i in issues) i.message]);
    }
    Account? acc(String? name) => name == null
        ? null
        : book.accounts.where((a) => a.answersTo(name)).firstOrNull;
    final old = id == null
        ? null
        : book.txns.where((t) => t.id == id).firstOrNull;
    final t = Txn(
      id: id ?? newId(),
      date: dateOnly(raw.date!),
      type: TxnType.fromLabel(raw.type)!,
      amount: rupeesToPaise(raw.amount!),
      accountId: acc(raw.account)!.id,
      toAccountId: acc(raw.toAccount)?.id,
      description: raw.description?.trim() ?? '',
      category: raw.category,
      entity: raw.entity,
      claim: Claim.fromLabel(raw.claim),
      partyId: raw.party == null
          ? null
          : book.parties
                .where(
                  (p) => normalizeName(p.name) == normalizeName(raw.party!),
                )
                .firstOrNull
                ?.id,
      notes: raw.notes,
      source: old?.source ?? TxnSource.sheet,
      sheetRef: old?.sheetRef,
      business: old?.business,
      // Not in the sheet: kept while the entry is still claimed.
      claimAmount: Claim.fromLabel(raw.claim).isClaimable
          ? old?.claimAmount
          : null,
    );
    return Parsed(t);
  }

  @override
  String? matchKey(Cells c) {
    final d = c['Date'];
    final a = cellNum(c['Amount']);
    if (d is! DateTime || a == null) return null;
    return '${norm(d)}|${norm(a)}|${normalizeName(cellText(c['Account']) ?? '')}';
  }

  @override
  String describe(Cells c) {
    final d = c['Date'];
    final a = cellNum(c['Amount']);
    return [
      if (d is DateTime) norm(d),
      cellText(c['Type']) ?? '',
      cellText(c['Description']) ?? '',
      if (a != null) formatInr(rupeesToPaise(a)),
      cellText(c['Account']) ?? '',
    ].where((x) => x.isNotEmpty).join(' · ');
  }
}
