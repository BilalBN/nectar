import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  List<Issue> check(RawEntry e) => validateEntry(
    e,
    accounts: allAccounts,
    parties: allParties,
    categories: ['Food and Dining', 'Fuel'],
  );

  test('a complete expense passes', () {
    expect(
      check(
        RawEntry(
          date: day(5),
          type: 'Expense',
          amount: 240,
          account: 'HDFC Bank',
          category: 'Food and Dining',
        ),
      ),
      isEmpty,
    );
  });

  test('account aliases and spacing are accepted', () {
    expect(
      check(
        RawEntry(
          date: day(5),
          type: 'expense',
          amount: 240,
          account: '  bilal - hdfc   savings ',
        ),
      ),
      isEmpty,
    );
  });

  test('missing basics are reported', () {
    final issues = check(RawEntry());
    expect(
      issues.map((i) => i.field),
      containsAll(['date', 'amount', 'type', 'account']),
    );
  });

  test('typos in names are caught', () {
    final issues = check(
      RawEntry(
        date: day(5),
        type: 'Expens',
        amount: 10,
        account: 'HDFC bnak',
        category: 'Foood',
      ),
    );
    expect(
      issues.map((i) => i.field),
      containsAll(['type', 'account', 'category']),
    );
  });

  test('transfers need a different to-account', () {
    expect(
      check(
        RawEntry(
          date: day(5),
          type: 'Transfer',
          amount: 10,
          account: 'HDFC Bank',
        ),
      ).map((i) => i.field),
      contains('toAccount'),
    );
    expect(
      check(
        RawEntry(
          date: day(5),
          type: 'Transfer',
          amount: 10,
          account: 'HDFC Bank',
          toAccount: 'Bilal - HDFC Savings',
        ),
      ).single.message,
      'From and to are the same account',
    );
  });

  test('lent, got back, borrowed and repaid need a known party', () {
    expect(
      check(
        RawEntry(date: day(5), type: 'Lent', amount: 10, account: 'HDFC Bank'),
      ).single.field,
      'party',
    );
    expect(
      check(
        RawEntry(
          date: day(5),
          type: 'Lent',
          amount: 10,
          account: 'HDFC Bank',
          party: 'Nobody',
        ),
      ).single.message,
      'Unknown party "Nobody"',
    );
  });

  test('zero or negative amounts are rejected', () {
    expect(
      check(
        RawEntry(
          date: day(5),
          type: 'Expense',
          amount: 0,
          account: 'HDFC Bank',
        ),
      ).single.field,
      'amount',
    );
  });
}
