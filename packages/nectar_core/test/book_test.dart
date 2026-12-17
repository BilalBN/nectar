import 'dart:convert';

import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

NectarBook sampleBook() => NectarBook(
  startDate: day(1, 10),
  accounts: List.of(allAccounts),
  parties: List.of(allParties),
  entities: ['Personal', 'CAX', 'C4B'],
  categories: [Category('Food and Dining', monthlyLimit: 800000)],
  monthlyLimit: rupeesToPaise(60000),
  recurring: [
    Recurring(
      id: 'rec-emi',
      name: 'EMI i20',
      matchWords: ['EMI i20'],
      amount: rupeesToPaise(16100),
      dayOfMonth: 7,
      accountId: hdfcBank.id,
      type: TxnType.expense,
      category: 'EMI and Loan',
    ),
  ],
  txns: [
    txn(
      TxnType.expense,
      240,
      hdfcCard,
      date: day(20, 10),
      description: 'Lunch',
      category: 'Food and Dining',
    ),
    txn(
      TxnType.expense,
      690,
      hdfcBank,
      description: 'Office 365',
      entity: 'CAX',
      claim: Claim.toClaim,
    ),
  ],
);

void main() {
  group('save format', () {
    test('a book survives a round trip through JSON', () {
      final b = sampleBook()
        ..setActualBalance(hdfcBank.id, rupeesToPaise(9000), day(20))
        ..addStatement(
          CardStatement(
            cardId: hdfcCard.id,
            date: day(13),
            total: rupeesToPaise(2240),
          ),
        )
        ..review.add(
          ReviewItem(
            id: 'r1',
            raw: RawEntry(
              type: 'Transfer',
              amount: 50,
              account: 'HDFC Bank',
              ref: 'Log!9',
            ),
            issues: [
              const Issue('toAccount', 'A transfer needs a "to" account'),
            ],
          ),
        );
      final text = jsonEncode(bookToJson(b));
      final back = bookFromJson(jsonDecode(text) as Map<String, Object?>);

      expect(jsonEncode(bookToJson(back)), text);
      expect(back.ledger.balance(hdfcBank.id), b.ledger.balance(hdfcBank.id));
      expect(back.ledger.due(cax.id).net, b.ledger.due(cax.id).net);
      expect(back.accounts.first.aliases, ['Bilal - HDFC Savings']);
      expect(back.review.single.issues.single.field, 'toAccount');
      expect(back.actuals[hdfcBank.id]!.amount, rupeesToPaise(9000));
      expect(back.latestStatement(hdfcCard.id)!.total, rupeesToPaise(2240));
    });

    test('a file from a newer app version is refused, not misread', () {
      final j = bookToJson(sampleBook())..['format'] = bookFormatVersion + 1;
      expect(() => bookFromJson(j), throwsFormatException);
    });
  });

  group('changes', () {
    test('saving an entry with an existing id replaces it', () {
      final b = sampleBook();
      final t = b.txns.first;
      b.saveTxn(t.copyWith(amount: rupeesToPaise(300)));
      expect(b.txns, hasLength(2));
      expect(b.txns.first.amount, rupeesToPaise(300));
      b.deleteTxn(t.id);
      expect(b.txns, hasLength(1));
    });

    test('a confirmed draft becomes an entry', () {
      final b = sampleBook();
      final d = b.quickEntry(clock: () => day(26)).parse('chai 40 on octane');
      final (t, issues) = b.entryFromDraft(d);
      expect(issues, isEmpty);
      expect(t!.amount, rupeesToPaise(40));
      expect(t.accountId, octane.id);
      expect(t.date, day(26));
    });

    test('an incomplete draft says what is missing', () {
      final b = sampleBook();
      final d = b.quickEntry(clock: () => day(26)).parse('lent to someone');
      final (t, issues) = b.entryFromDraft(d);
      expect(t, isNull);
      expect(issues.map((i) => i.field), containsAll(['amount', 'party']));
    });

    test('a transfer to the same account is refused', () {
      final b = sampleBook();
      final d = Draft(text: '', date: day(5))
        ..type = TxnType.transfer
        ..amount = 100
        ..accountId = hdfcBank.id
        ..toAccountId = hdfcBank.id;
      expect(b.entryFromDraft(d).$2.single.field, 'toAccount');
    });

    test('fixing a held-back row imports it and clears it from review', () {
      final b = sampleBook()
        ..review.add(
          ReviewItem(
            id: 'r1',
            raw: RawEntry(
              date: day(6),
              type: 'Transfer',
              amount: 50,
              account: 'HDFC Bank',
            ),
            issues: [const Issue('toAccount', 'missing')],
          ),
        );
      final stillBad = b.resolveReview('r1', b.review.first.raw);
      expect(stillBad.$1, isNull);
      expect(b.review, hasLength(1));

      final (t, issues) = b.resolveReview(
        'r1',
        RawEntry(
          date: day(6),
          type: 'Transfer',
          amount: 50,
          account: 'HDFC Bank',
          toAccount: 'PhonePe Wallet',
        ),
      );
      expect(issues, isEmpty);
      expect(t!.toAccountId, phonepe.id);
      expect(b.review, isEmpty);
    });
  });

  group('due soon', () {
    test('a card bill after its statement, less what was paid', () {
      final b = sampleBook();
      // HDFC card: statement day 13, due day 2; opening owed 2000, plus
      // the 240 lunch in October.
      b.saveTxn(txn(TxnType.expense, 1000, hdfcCard, date: day(5)));
      var due = b.dueSoon(day(26)).where((d) => d.isCard).single;
      expect(due.date, day(2, 12));
      expect(due.amount, rupeesToPaise(3240));

      b.saveTxn(
        txn(TxnType.transfer, 1000, hdfcBank, to: hdfcCard, date: day(20)),
      );
      due = b.dueSoon(day(26)).where((d) => d.isCard).single;
      expect(due.amount, rupeesToPaise(2240));
    });

    test('an entered statement total and due date win over the estimate', () {
      final b = sampleBook()
        ..addStatement(
          CardStatement(
            cardId: hdfcCard.id,
            date: day(13),
            total: rupeesToPaise(2500),
            dueDate: day(3, 12),
          ),
        );
      final due = b.dueSoon(day(26)).where((d) => d.isCard).single;
      expect(due.amount, rupeesToPaise(2500));
      expect(due.date, day(3, 12));
    });

    test('a paid card drops off the list', () {
      final b = sampleBook()
        ..saveTxn(
          txn(TxnType.transfer, 2240, hdfcBank, to: hdfcCard, date: day(20)),
        );
      expect(b.dueSoon(day(26)).where((d) => d.isCard), isEmpty);
    });

    test('a recurring payment is due until it is logged that month', () {
      final b = sampleBook();
      var emi = b.dueSoon(day(1, 12)).where((d) => d.recurringId != null);
      expect(emi.single.date, day(7, 12));
      expect(emi.single.amount, rupeesToPaise(16100));

      b.saveTxn(
        txn(
          TxnType.expense,
          16100,
          hdfcBank,
          date: day(6, 12),
          description: 'EMI i20 December',
        ),
      );
      emi = b.dueSoon(day(1, 12)).where((d) => d.recurringId != null);
      expect(emi, isEmpty);
    });

    test('nothing beyond the window', () {
      final b = sampleBook()
        ..saveTxn(
          txn(
            TxnType.expense,
            16100,
            hdfcBank,
            date: day(7),
            description: 'i20',
          ),
        );
      expect(b.dueSoon(day(10), days: 3), isEmpty);
    });

    test('a payment whose day has passed shows as overdue until paid', () {
      final b = sampleBook();
      final emi = b.dueSoon(day(10), days: 3).single;
      expect(emi.date, day(7));
      expect(emi.recurringId, isNotNull);
    });
  });
}
