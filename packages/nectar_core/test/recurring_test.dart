import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

Recurring sip(String n, int dayOfMonth, {num amount = 2000}) => Recurring(
  id: 'sip-$n',
  name: 'SIP Contribution - $n Set',
  matchWords: ['SIP $n'],
  amount: rupeesToPaise(amount),
  dayOfMonth: dayOfMonth,
  accountId: hdfcBank.id,
  type: TxnType.expense,
  category: 'Investment and SIP',
);

NectarBook book() => NectarBook(
  startDate: day(1, 10),
  accounts: List.of(allAccounts),
  recurring: [
    sip('1st', 1, amount: 4500),
    sip('2nd', 7),
    sip('3rd', 15),
    sip('4th', 19),
    sip('5th', 26),
  ],
);

Txn sipEntry(int d, {num amount = 2000}) => txn(
  TxnType.expense,
  amount,
  hdfcBank,
  date: day(d, 12),
  description: 'SIP',
  category: 'Investment and SIP',
);

void main() {
  test('plain "SIP 2000" entries find their own set by day', () {
    final b = book();
    final e19 = sipEntry(19), e7 = sipEntry(8), e1 = sipEntry(1, amount: 4500);
    b.txns.addAll([e19, e7, e1]);
    final m = matchRecurringMonth(b, 2026, 12);
    expect(m[e19.id]!.id, 'sip-4th');
    expect(m[e7.id]!.id, 'sip-2nd');
    expect(m[e1.id]!.id, 'sip-1st');
    // Still due this month: the 3rd and 5th.
    final due = b.dueSoon(day(14, 12), days: 20).map((d) => d.recurringId);
    expect(due, containsAll(['sip-3rd', 'sip-5th']));
    expect(due, isNot(contains('sip-4th')));
  });

  test('each plan takes one entry a month; a different amount is no match', () {
    final b = book();
    final a = sipEntry(19), c = sipEntry(20), odd = sipEntry(19, amount: 9000);
    b.txns.addAll([a, c, odd]);
    final m = matchRecurringMonth(b, 2026, 12);
    expect(m[a.id]!.id, 'sip-4th');
    expect(m[c.id]!.id, isNot('sip-4th'), reason: 'the 4th is taken');
    expect(m[odd.id], isNull);
  });

  test('what you say wins, including "not a regular payment"', () {
    final b = book();
    final e = sipEntry(19);
    b.txns.add(e);
    final s = SyncedBook(b, SyncState.fresh());
    s.linkRecurring(e.id, 'sip-5th');
    expect(recurringFor(b, e)!.id, 'sip-5th');
    s.linkRecurring(e.id, '');
    expect(recurringFor(b, e), isNull);
    s.linkRecurring(e.id, null);
    expect(recurringFor(b, e)!.id, 'sip-4th');
    expect(bookFromJson(bookToJson(b)).recurringLinks, isEmpty);
    s.linkRecurring(e.id, 'sip-5th');
    expect(bookFromJson(bookToJson(b)).recurringLinks[e.id], 'sip-5th');
  });

  test('a new entry guesses the unpaid plan nearest its day', () {
    final b = book()..txns.add(sipEntry(19));
    final guess = recurringGuess(b, sipEntry(21));
    expect(guess!.id, isNot('sip-4th'));
    expect(guess.id, 'sip-5th');
  });

  test('a paused plan is never due', () {
    final b = book();
    b.recurring[4] = b.recurring[4].copyWith(paused: true);
    final due = b.dueSoon(day(20, 12), days: 10).map((d) => d.recurringId);
    expect(due, isNot(contains('sip-5th')));
    expect(recurringFromJson(recurringToJson(b.recurring[4])).paused, isTrue);
  });

  test('total out: spending plus investments, without moving money', () {
    final b = book();
    b.txns.addAll([
      sipEntry(19),
      txn(
        TxnType.expense,
        500,
        hdfcBank,
        date: day(3, 12),
        category: 'Food and Dining',
      ),
      txn(
        TxnType.refund,
        100,
        hdfcBank,
        date: day(4, 12),
        category: 'Food and Dining',
      ),
      txn(TxnType.transfer, 9000, hdfcBank, to: hdfcCard, date: day(5, 12)),
      txn(TxnType.expense, 700, hdfcBank, date: day(6, 12), entity: 'CAX'),
    ]);
    final t = totalOut(b, 2026, 12);
    expect(t.spent, rupeesToPaise(400));
    expect(t.invested, rupeesToPaise(2000));
  });

  test('paying off a loan is left out of monthly spend; its EMI is not', () {
    final b = book()
      ..parties.add(sajan)
      ..recurring.add(
        Recurring(
          id: 'emi',
          name: 'Sajan EMI',
          matchWords: ['Sajan'],
          amount: rupeesToPaise(11565),
          dayOfMonth: 7,
          accountId: hdfcBank.id,
          type: TxnType.expense,
          category: 'EMI and Loan',
        ),
      );
    Txn loan(num amount, int d, String what) => txn(
      TxnType.repaid,
      amount,
      hdfcBank,
      date: day(d, 12),
      description: what,
      category: 'EMI and Loan',
      party: sajan,
    );
    final emi = loan(11565, 7, 'Sajan EMI');
    final payoff = loan(150000, 10, 'Paid off Sajan loan');
    final food = txn(
      TxnType.expense,
      500,
      hdfcBank,
      date: day(3, 12),
      category: 'Food and Dining',
    );
    b.txns.addAll([emi, payoff, food]);
    expect(inSpend(b, emi), isTrue);
    expect(inSpend(b, payoff), isFalse, reason: 'far off the EMI amount');
    var t = totalOut(b, 2026, 12);
    expect(t.spent, rupeesToPaise(11565 + 500));
    expect(t.leftOut, rupeesToPaise(150000));
    final pie = spendByCategory(b, day(1, 12), day(31, 12));
    expect(
      pie.firstWhere((r) => r.category == 'EMI and Loan').amount,
      rupeesToPaise(11565),
    );
    expect(leftOutOfSpend(b, day(1, 12), day(31, 12)), [payoff]);
    final all = spendByCategory(b, day(1, 12), day(31, 12), withLeftOut: true);
    expect(
      all.firstWhere((r) => r.category == 'EMI and Loan').amount,
      rupeesToPaise(161565),
    );
    // Your say wins, both ways, and syncs.
    final s = SyncedBook(b, SyncState.fresh());
    s.setInSpend(payoff.id, true);
    s.setInSpend(food.id, false);
    t = totalOut(b, 2026, 12);
    expect(t.spent, rupeesToPaise(161565));
    expect(t.leftOut, rupeesToPaise(500));
    final back = bookFromJson(bookToJson(b));
    expect(back.spendOverrides, {payoff.id: true, food.id: false});
    s.setInSpend(food.id, null);
    expect(inSpend(b, food), isTrue);
  });
}
