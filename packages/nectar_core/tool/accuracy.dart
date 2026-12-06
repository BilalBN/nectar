// Measures how well quick entry reads your own entries. Each entry is hidden
// in turn, typed back as "<description> <amount>", and read using the rest
// as history.
//
//   dart run tool/accuracy.dart path/to/Personal_Finance.xlsx [--misses]
import 'dart:io';

import 'package:nectar_core/nectar_core.dart';

void main(List<String> a) {
  final imp = PersonalSheetImport.fromXlsx(File(a.first).readAsBytesSync());
  final txns = imp.txns;
  final stats = <String, List<int>>{};
  void score(String k, bool ok) => (stats[k] ??= [0, 0])
    ..[0] += ok ? 1 : 0
    ..[1] += 1;
  final misses = <String>[];
  for (var i = 0; i < txns.length; i++) {
    final t = txns[i];
    final qe = QuickEntry(
      accounts: imp.accounts,
      parties: imp.parties,
      recurring: imp.recurring,
      entities: imp.entities,
      categories: [for (final c in imp.categories) c.name],
      history: [...txns.take(i), ...txns.skip(i + 1)],
      clock: () => t.date,
    );
    final amt = formatInr(t.amount, symbol: false).replaceAll(',', '');
    final d = qe.parse('${t.description} $amt');
    score('amount', d.amount == t.amount);
    if (d.amount != t.amount) {
      misses.add('AMOUNT ${t.description} $amt -> ${d.amount}');
    }
    score('type', d.type == t.type);
    if (t.type == TxnType.expense) {
      score('category (expenses)', d.category == t.category);
      score(
        'entity (expenses)',
        (d.entity ?? 'Personal') == (t.entity ?? 'Personal'),
      );
      score('claim (expenses)', d.claim == t.claim);
    }
    score('account (not said)', d.accountId == t.accountId);
    // A named person fills the party once the type is set to money owed.
    if (t.type.needsParty) {
      score('party', (d.partyId ?? d.mentionedPartyId) == t.partyId);
    }
    // Same entry with the account said out loud.
    final acc = imp.accounts.firstWhere((x) => x.id == t.accountId);
    final spoken = t.type == TxnType.transfer
        ? '${t.description} $amt from ${acc.name} to ${imp.accounts.firstWhere((x) => x.id == t.toAccountId).name}'
        : '${t.description} $amt on ${acc.name}';
    final d2 = qe.parse(spoken);
    score('account (said)', d2.accountId == t.accountId);
    if (d2.accountId != t.accountId) {
      misses.add('ACCOUNT "$spoken" -> ${d2.accountId}');
    }
    if (t.type == TxnType.transfer) {
      score('to-account (said)', d2.toAccountId == t.toAccountId);
    }
    if (d.type != t.type) {
      misses.add(
        'TYPE ${t.type.label.padRight(8)} ${t.description} -> ${d.type.label}',
      );
    }
  }
  for (final e in stats.entries) {
    print(
      '${e.key.padRight(22)} ${e.value[0]}/${e.value[1]}  ${(100 * e.value[0] / e.value[1]).toStringAsFixed(0)}%',
    );
  }
  if (a.contains('--misses')) print('\n${misses.join('\n')}');
}
