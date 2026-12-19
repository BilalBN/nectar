import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  Ledger ledger(List<Txn> txns, {Paise? limit}) => Ledger(
    accounts: allAccounts,
    parties: allParties,
    txns: txns,
    startDate: day(1, 10),
    monthlyLimit: limit,
  );

  group('balances', () {
    test('bank: opening plus money in minus money out', () {
      final l = ledger([
        txn(TxnType.expense, 300, hdfcBank),
        txn(TxnType.income, 5000, hdfcBank),
        txn(TxnType.refund, 50, hdfcBank),
        txn(TxnType.lent, 1000, hdfcBank, party: sajan),
      ]);
      expect(
        l.balance(hdfcBank.id),
        rupeesToPaise(10000 - 300 + 5000 + 50 - 1000),
      );
    });

    test('card: spending increases what you owe, payments reduce it', () {
      final l = ledger([
        txn(TxnType.expense, 500, hdfcCard),
        txn(TxnType.transfer, 1500, hdfcBank, to: hdfcCard),
      ]);
      // opening owed 2000 + 500 spent - 1500 paid = 1000 owed
      expect(l.cardOwed(hdfcCard.id), rupeesToPaise(1000));
      expect(l.balance(hdfcCard.id), -rupeesToPaise(1000));
      expect(l.balance(hdfcBank.id), rupeesToPaise(8500));
    });

    test('a transfer moves money without changing the total held', () {
      final before = ledger([]).moneyHeld;
      final after = ledger([txn(TxnType.transfer, 4000, hdfcBank, to: phonepe)])
          .moneyHeld;
      expect(after, before);
    });

    test('entries before the start date are ignored', () {
      final l = ledger([txn(TxnType.expense, 999, hdfcBank, date: day(30, 9))]);
      expect(l.balance(hdfcBank.id), rupeesToPaise(10000));
    });

    test('money held excludes cards; card outstanding sums cards', () {
      final l = ledger([txn(TxnType.expense, 100, mayura)]);
      expect(l.moneyHeld, rupeesToPaise(10000 + 5000));
      expect(l.cardOutstanding, rupeesToPaise(2000 + 100));
    });
  });

  group('dues', () {
    test('lent and got back', () {
      final l = ledger([
        txn(TxnType.lent, 2000, hdfcBank, party: sajan),
        txn(TxnType.gotBack, 500, hdfcBank, party: sajan),
      ]);
      expect(l.due(sajan.id).net, rupeesToPaise(1500));
      expect(l.due(sajan.id).status, 'They Owe Me');
    });

    test('claimable expenses count towards the entity of the same name', () {
      final l = ledger([
        txn(
          TxnType.expense,
          690,
          hdfcBank,
          entity: 'CAX',
          claim: Claim.toClaim,
        ),
        txn(TxnType.expense, 100, hdfcBank, entity: 'CAX'), // not claimable
        txn(TxnType.gotBack, 300, hdfcBank, party: cax),
      ]);
      // opening 1000 + 690 claimable - 300 got back
      expect(l.due(cax.id).net, rupeesToPaise(1390));
    });

    test('transfers from a linked account count as borrowing', () {
      final l = ledger([
        txn(TxnType.transfer, 3000, friendBank, to: hdfcBank, party: pot),
        txn(TxnType.transfer, 1000, hdfcBank, to: friendBank, party: pot),
      ]);
      expect(l.due(pot.id).net, -rupeesToPaise(2000));
      expect(l.due(pot.id).status, 'I Owe');
      expect(l.iOweOthers, rupeesToPaise(2000));
    });
  });

  group('cards', () {
    test('statement check spots missing entries', () {
      final l = ledger([
        txn(TxnType.expense, 1000, hdfcCard, date: day(5)),
        txn(TxnType.expense, 200, hdfcCard, date: day(20)), // next cycle
      ]);
      final check = l.checkStatement(hdfcCard.id, day(12), rupeesToPaise(3020));
      // tracked: 2000 opening + 1000 = 3000; statement 3020
      expect(check.tracked, rupeesToPaise(3000));
      expect(check.difference, rupeesToPaise(20));
      expect(check.status, 'Missing Entries');
      expect(
        l.checkStatement(hdfcCard.id, day(12), rupeesToPaise(3000)).status,
        'Matches',
      );
    });

    test('cycle spends only count the window', () {
      final l = ledger([
        txn(TxnType.expense, 1000, hdfcCard, date: day(5)),
        txn(TxnType.expense, 200, hdfcCard, date: day(20)),
      ]);
      expect(
        l.cycleSpends(hdfcCard.id, day(13, 10), day(12)),
        rupeesToPaise(1000),
      );
    });
  });

  group('month summary', () {
    test('personal spend follows the sheet rules', () {
      final l = ledger([
        txn(TxnType.expense, 400, hdfcBank, date: day(3), entity: 'Personal'),
        txn(TxnType.expense, 100, hdfcBank, date: day(3)), // blank = personal
        txn(TxnType.expense, 900, hdfcBank, date: day(3), entity: 'CAX'),
        txn(
          TxnType.expense,
          2000,
          hdfcBank,
          date: day(3),
          category: 'Investment and SIP',
        ),
        txn(TxnType.refund, 50, hdfcBank, date: day(3), entity: 'Personal'),
        txn(
          TxnType.repaid,
          1300,
          hdfcBank,
          date: day(3),
          category: 'EMI and Loan',
          party: sajan,
        ),
        txn(TxnType.income, 7000, hdfcBank, date: day(3)),
        txn(TxnType.expense, 999, hdfcBank, date: day(3, 10)), // other month
      ], limit: rupeesToPaise(60000));
      final m = l.month(2026, 11);
      expect(m.personalSpend, rupeesToPaise(400 + 100 - 50 + 1300));
      expect(m.invested, rupeesToPaise(2000));
      expect(m.entitySpend, {'CAX': rupeesToPaise(900)});
      expect(m.income, rupeesToPaise(7000));
      expect(m.remaining, rupeesToPaise(60000 - 1750));
    });
  });
}
