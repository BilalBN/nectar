// Imports a Personal Finance workbook and prints Nectar's balances, dues and
// this month's summary, so they can be compared with the sheet's own tabs.
//
//   dart run tool/verify_sheet.dart path/to/Personal_Finance.xlsx [--json]
import 'dart:convert';
import 'dart:io';

import 'package:nectar_core/nectar_core.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln(
      'Usage: dart run tool/verify_sheet.dart <file.xlsx> [--json]',
    );
    exit(64);
  }
  final imp = PersonalSheetImport.fromXlsx(File(args.first).readAsBytesSync());
  final ledger = Ledger(
    accounts: imp.accounts,
    parties: imp.parties,
    txns: imp.txns,
    startDate: imp.startDate,
    monthlyLimit: imp.monthlyLimit,
  );
  final now = DateTime.now();
  final m = ledger.month(now.year, now.month);
  final out = {
    'imported': imp.txns.length,
    'needsReview': [for (final p in imp.problems) p.toString()],
    'accounts': {
      for (final a in imp.accounts) a.name: paiseToRupees(ledger.balance(a.id)),
    },
    'moneyHeld': paiseToRupees(ledger.moneyHeld),
    'cardOutstanding': paiseToRupees(ledger.cardOutstanding),
    'dues': {
      for (final p in imp.parties) p.name: paiseToRupees(ledger.due(p.id).net),
    },
    'othersOweMe': paiseToRupees(ledger.othersOweMe),
    'iOwe': paiseToRupees(ledger.iOweOthers),
    'month': {
      'income': paiseToRupees(m.income),
      'personalSpend': paiseToRupees(m.personalSpend),
      'invested': paiseToRupees(m.invested),
      for (final e in m.entitySpend.entries) e.key: paiseToRupees(e.value),
    },
    'recurring': imp.recurring.length,
    'categories': imp.categories.length,
  };
  if (args.contains('--json')) {
    print(const JsonEncoder.withIndent('  ').convert(out));
    return;
  }
  print(
    'Imported ${imp.txns.length} entries; ${imp.problems.length} need review.',
  );
  for (final p in imp.problems) {
    print('  ! $p');
  }
  print('\nBalances');
  for (final a in imp.accounts) {
    print(
      '  ${a.name.padRight(22)} ${formatInr(ledger.balance(a.id)).padLeft(14)}',
    );
  }
  print('\nMoney held        ${formatInr(ledger.moneyHeld)}');
  print('Card outstanding  ${formatInr(ledger.cardOutstanding)}');
  print('Others owe me     ${formatInr(ledger.othersOweMe)}');
  print('I owe others      ${formatInr(ledger.iOweOthers)}');
  print(
    '\nThis month: personal spend ${formatInr(m.personalSpend)}'
    '${m.limit == null ? '' : ' of ${formatInr(m.limit!)}'}',
  );
}
