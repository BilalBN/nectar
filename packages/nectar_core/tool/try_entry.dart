// Reads sentences the way the app's quick add will, using your sheet as
// history.
//
//   dart run tool/try_entry.dart Personal_Finance.xlsx "450 petrol on Octane"
import 'dart:io';

import 'package:nectar_core/nectar_core.dart';

void main(List<String> a) {
  final imp = PersonalSheetImport.fromXlsx(File(a.first).readAsBytesSync());
  final qe = QuickEntry(
    accounts: imp.accounts,
    parties: imp.parties,
    recurring: imp.recurring,
    entities: imp.entities,
    categories: [for (final c in imp.categories) c.name],
    history: imp.txns,
  );
  String n(String? id) => id == null
      ? '-'
      : imp.accounts.where((x) => x.id == id).map((x) => x.name).firstOrNull ??
            imp.parties.firstWhere((p) => p.id == id).name;
  for (final s in a.skip(1)) {
    final d = qe.parse(s);
    print(
      '"$s"\n   ${d.type.label} · ${d.amount == null ? '?' : formatInr(d.amount!)} · ${n(d.accountId)}${d.toAccountId != null ? ' → ${n(d.toAccountId)}' : ''} · ${d.category ?? '-'} · ${d.entity ?? '-'} · ${d.claim.label} · party ${n(d.partyId)} · ${d.date.toIso8601String().substring(0, 10)}\n   desc "${d.description}"  check: ${d.toCheck}',
    );
  }
}
