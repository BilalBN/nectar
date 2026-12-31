import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

bool personal(String? e) => e == null || normalizeName(e) == 'personal';

NectarBook bookWith(List<Txn> txns) => NectarBook(
  startDate: day(1),
  accounts: [hdfcBank],
  parties: [],
  categories: [],
  entities: ['Personal', 'CAX'],
  txns: txns,
);

void main() {
  test('claiming less: the claim is the smaller amount, the rest is yours', () {
    final t = txn(
      TxnType.expense,
      1000,
      hdfcBank,
      category: 'Travel',
      entity: 'CAX',
      claim: Claim.toClaim,
    ).copyWith(claimAmount: rupeesToPaise(800));
    final b = bookWith([t]);

    final cax = claimsByCompany(b).single;
    expect(cax.toClaim, rupeesToPaise(800));

    final mine = spendByCategory(b, day(1), day(30), include: personal);
    expect(mine.single.amount, rupeesToPaise(200));
    final theirs = spendByCategory(
      b,
      day(1),
      day(30),
      include: (e) => e == 'CAX',
    );
    expect(theirs.single.amount, rupeesToPaise(800));

    final m = b.ledger.month(day(1).year, day(1).month);
    expect(m.personalSpend, rupeesToPaise(200));
    expect(m.entitySpend['CAX'], rupeesToPaise(800));

    // The money that left the account is still the whole bill.
    expect(
      b.ledger.balance(hdfcBank.id),
      bookWith([]).ledger.balance(hdfcBank.id) - rupeesToPaise(1000),
    );
  });

  test('claiming more: only the claim grows; your spend is unchanged', () {
    final t = txn(
      TxnType.expense,
      1000,
      hdfcBank,
      category: 'Travel',
      entity: 'CAX',
      claim: Claim.claimed,
    ).copyWith(claimAmount: rupeesToPaise(1200));
    final b = bookWith([t]);
    expect(claimsByCompany(b).single.claimed, rupeesToPaise(1200));
    expect(t.unclaimed, 0);
    expect(spendByCategory(b, day(1), day(30), include: personal), isEmpty);
    final m = b.ledger.month(day(1).year, day(1).month);
    expect(m.personalSpend, 0);
    expect(m.entitySpend['CAX'], rupeesToPaise(1000));
  });

  test('kept through save and load, dropped when it is no longer a claim', () {
    final t = txn(
      TxnType.expense,
      1000,
      hdfcBank,
      entity: 'CAX',
      claim: Claim.toClaim,
    ).copyWith(claimAmount: 80000);
    expect(txnFromJson(txnToJson(t)).claimAmount, 80000);
    expect(
      txnFromJson(txnToJson(t.copyWith(clearClaimAmount: true))).claimAmount,
      isNull,
    );
    // Not a claim: nothing unclaimed, even with an old amount on it.
    expect(t.copyWith(claim: Claim.none).unclaimed, 0);
  });
}
