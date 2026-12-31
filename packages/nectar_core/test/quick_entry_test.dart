import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  final history = [
    txn(
      TxnType.expense,
      240,
      hdfcCard,
      description: 'Lunch at food court',
      category: 'Food and Dining',
      entity: 'Personal',
    ),
    txn(
      TxnType.expense,
      280,
      hdfcCard,
      description: 'Lunch with team',
      category: 'Food and Dining',
      entity: 'Personal',
    ),
    txn(
      TxnType.expense,
      489,
      mayura,
      description: 'Google Gemini subscription',
      category: 'Software and Subscriptions',
      entity: 'C4B',
      claim: Claim.toClaim,
    ),
    txn(
      TxnType.expense,
      150,
      hdfcCard,
      description: 'Parking Gopalan mall CAX',
      category: 'Vehicle Upkeep and Toll',
      entity: 'CAX',
      claim: Claim.toClaim,
    ),
    txn(
      TxnType.transfer,
      9000,
      hdfcBank,
      to: hdfcCard,
      description: 'HDFC RuPay card bill',
    ),
    txn(
      TxnType.lent,
      2000,
      hdfcBank,
      description: 'Sajan EMI',
      category: 'EMI and Loan',
      party: sajan,
    ),
  ];
  final recurring = [
    Recurring(
      id: 'rec-sip',
      name: 'SIP Contribution',
      matchWords: ['SIP'],
      amount: rupeesToPaise(4500),
      dayOfMonth: 1,
      accountId: hdfcBank.id,
      type: TxnType.expense,
      category: 'Investment and SIP',
      entity: 'Personal',
    ),
  ];

  QuickEntry reader() => QuickEntry(
    accounts: allAccounts,
    parties: allParties,
    recurring: recurring,
    history: history,
    clock: () => DateTime.utc(2026, 11, 26, 18), // a Thursday
  );

  group('amount', () {
    test('reads plain, grouped, k, lakh, ₹ and sums', () {
      final q = reader();
      expect(q.parse('lunch 240').amount, rupeesToPaise(240));
      expect(q.parse('paid 21,600 to vendor').amount, rupeesToPaise(21600));
      expect(q.parse('13k family loan').amount, rupeesToPaise(13000));
      expect(q.parse('1.5 lakh advance').amount, rupeesToPaise(150000));
      expect(q.parse('dinner ₹479').amount, rupeesToPaise(479));
      expect(q.parse('dinner rs 479').amount, rupeesToPaise(479));
      expect(q.parse('lunch 240+390').amount, rupeesToPaise(630));
    });

    test('ignores numbers inside names and litres', () {
      final q = reader();
      expect(q.parse('dinner T5 G5 441').amount, rupeesToPaise(441));
      expect(q.parse('petrol i20 20L 2289.40').amount, 228940);
    });

    test('flags a guess when two plain numbers appear', () {
      final d = reader().parse('2 coffees 240');
      expect(d.amount, rupeesToPaise(240));
      expect(d.confidence['amount'], Confidence.medium);
    });
  });

  group('date', () {
    test('today by default, yesterday and day before', () {
      final q = reader();
      expect(q.parse('lunch 240').date, DateTime.utc(2026, 11, 26));
      expect(q.parse('lunch 240 yesterday').date, DateTime.utc(2026, 11, 25));
      expect(
        q.parse('lunch 240 day before yesterday').date,
        DateTime.utc(2026, 11, 24),
      );
    });

    test('day and month, slashes and weekdays', () {
      final q = reader();
      expect(q.parse('lunch 240 on 23 nov').date, DateTime.utc(2026, 11, 23));
      expect(q.parse('lunch 240 nov 3rd').date, DateTime.utc(2026, 11, 3));
      expect(q.parse('lunch 240 23/11').date, DateTime.utc(2026, 11, 23));
      expect(q.parse('lunch 240 monday').date, DateTime.utc(2026, 11, 23));
      // A date well ahead is last year's.
      expect(q.parse('lunch 240 on 20 dec').date, DateTime.utc(2025, 12, 20));
    });

    test('date words never become the amount', () {
      final d = reader().parse('lunch 240 on 23 nov');
      expect(d.amount, rupeesToPaise(240));
      expect(d.description, 'Lunch');
    });
  });

  group('accounts', () {
    test('a unique word names the account', () {
      final d = reader().parse('450 petrol on octane');
      expect(d.accountId, octane.id);
      expect(d.confidence['account'], Confidence.high);
      expect(d.category, 'Fuel');
      expect(d.description, 'Petrol');
    });

    test('"hdfc" means the bank unless a card is mentioned', () {
      final q = reader();
      expect(q.parse('rent 9000 from hdfc').accountId, hdfcBank.id);
      expect(q.parse('dinner 479 hdfc card').accountId, hdfcCard.id);
    });

    test('aliases from the business sheet work', () {
      final d = reader().parse('500 from bilal - hdfc savings');
      expect(d.accountId, hdfcBank.id);
    });

    test('the paying account is the one after "on"', () {
      final d = reader().parse('phonepe loading charge 608 on mayura');
      expect(d.accountId, mayura.id);
      expect(d.type, TxnType.expense);
    });

    test('without an account, history decides and asks to check', () {
      final d = reader().parse('lunch 300');
      expect(d.accountId, hdfcCard.id);
      expect(d.toCheck, contains('account'));
    });
  });

  group('type', () {
    test('card bill is a transfer from where bills usually come from', () {
      final d = reader().parse('hdfc rupay bill 9110');
      expect(d.type, TxnType.transfer);
      expect(d.toAccountId, hdfcCard.id);
      expect(d.accountId, hdfcBank.id);
      expect(d.description, 'HDFC RuPay CC bill payment');
    });

    test('top up a wallet from a card', () {
      final d = reader().parse('phonepe top up 40k from mayura');
      expect(d.type, TxnType.transfer);
      expect(d.accountId, mayura.id);
      expect(d.toAccountId, phonepe.id);
      expect(d.amount, rupeesToPaise(40000));
    });

    test('a fee on a wallet load is an expense', () {
      final d = reader().parse('wallet load fee 1240 on octane');
      expect(d.type, TxnType.expense);
      expect(d.accountId, octane.id);
    });

    test('lent, got back, borrowed and repaid with a party', () {
      final q = reader();
      final lent = q.parse('lent 2000 to Sajan');
      expect(lent.type, TxnType.lent);
      expect(lent.partyId, sajan.id);
      expect(lent.isComplete, isTrue);

      final back = q.parse('got back 1,50,000 from CAX');
      expect(back.type, TxnType.gotBack);
      expect(back.partyId, cax.id);
      expect(back.category, isNull);

      expect(q.parse('borrowed 5000 from sajan').type, TxnType.borrowed);
      expect(q.parse('repaid 5000 to sajan').type, TxnType.repaid);
    });

    test('income and refunds', () {
      final q = reader();
      expect(q.parse('salary 90000 hdfc').type, TxnType.income);
      expect(q.parse('cashback 50 phonepe').type, TxnType.income);
      expect(q.parse('myntra refund 799 mayura').type, TxnType.refund);
    });
  });

  group('entity and claims', () {
    test('"for C4B" tags the entity and marks it to claim', () {
      final d = reader().parse('Gemini 489 on Mayura for C4B');
      expect(d.entity, 'C4B');
      expect(d.claim, Claim.toClaim);
      expect(d.category, 'Software and Subscriptions');
      expect(d.description, 'Gemini');
    });

    test('history fills entity and claim', () {
      final d = reader().parse('parking 150');
      expect(d.entity, 'CAX');
      expect(d.claim, Claim.toClaim);
    });

    test('a name on a plain expense is not treated as a loan', () {
      final d = reader().parse('lunch with sajan 300 for CAX');
      expect(d.type, TxnType.expense);
      expect(d.partyId, isNull);
    });
  });

  group('recurring', () {
    test('a match word fills the whole entry', () {
      final d = reader().parse('SIP');
      expect(d.recurringId, 'rec-sip');
      expect(d.amount, rupeesToPaise(4500));
      expect(d.accountId, hdfcBank.id);
      expect(d.category, 'Investment and SIP');
      expect(d.toCheck, contains('amount'));
    });

    test('a spoken amount overrides the usual one', () {
      expect(reader().parse('SIP 5000').amount, rupeesToPaise(5000));
    });
  });

  test('learns from a correction', () {
    final q = reader();
    expect(q.parse('chai 40').category, 'Food and Dining');
    final d = q.parse('zeon recharge 500 octane');
    expect(d.category, isNot('Fuel'));
    q.learn(
      txn(
        TxnType.expense,
        500,
        octane,
        description: 'Zeon recharge',
        category: 'Fuel',
        entity: 'Personal',
      ),
    );
    expect(q.parse('zeon recharge 650').category, 'Fuel');
    expect(q.parse('zeon recharge 650').accountId, octane.id);
  });

  test('an empty sentence gives an incomplete draft, not an error', () {
    final d = reader().parse('');
    expect(d.amount, isNull);
    expect(d.isComplete, isFalse);
    expect(d.toCheck, contains('amount'));
  });
}
