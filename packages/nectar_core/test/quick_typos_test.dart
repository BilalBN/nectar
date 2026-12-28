import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  // Thursday 26 Nov 2026.
  QuickEntry reader() => QuickEntry(
    accounts: allAccounts,
    parties: allParties,
    recurring: const [],
    history: const [],
    clock: () => DateTime.utc(2026, 11, 26, 18),
  );

  test('a misspelt "yesterday" is the date, not part of the description', () {
    final d = reader().parse(
      'Juice self Hilte Mall Movie yeseterday 190 hdfc rupay',
    );
    expect(d.date, DateTime.utc(2026, 11, 25));
    expect(d.description, 'Juice self Hilte Mall Movie');
    expect(d.amount, rupeesToPaise(190));
    expect(d.accountId, hdfcCard.id);
  });

  test('other date typos', () {
    final q = reader();
    for (final (text, date) in [
      ('tea 20 yesterdy', DateTime.utc(2026, 11, 25)),
      ('tea 20 ysterday', DateTime.utc(2026, 11, 25)),
      ('tea 20 todya', DateTime.utc(2026, 11, 26)),
      ('tea 20 day befor yesterday', DateTime.utc(2026, 11, 24)),
      ('tea 20 on firday', DateTime.utc(2026, 11, 20)),
      ('tea 20 wednsday', DateTime.utc(2026, 11, 25)),
      ('tea 20 on 23 novmber', DateTime.utc(2026, 11, 23)),
    ]) {
      final d = q.parse(text);
      expect(d.date, date, reason: text);
      expect(d.description, 'Tea', reason: text);
    }
  });

  test('real words close to date words stay in the description', () {
    final q = reader();
    for (final (text, desc) in [
      ('toddy 120', 'Toddy'),
      ('sundae 90', 'Sundae'),
      ('monkey toy 300', 'Monkey toy'),
      ('mondays gym 500', 'Mondays gym'),
      ('march past tickets 200', 'March past tickets'),
    ]) {
      final d = q.parse(text);
      expect(d.date, DateTime.utc(2026, 11, 26), reason: text);
      expect(d.description, desc, reason: text);
    }
  });

  test('an account name one letter off still picks the account', () {
    final q = reader();
    final a = q.parse('lunch 240 on mayrua');
    expect(a.accountId, mayura.id);
    expect(a.description, 'Lunch');
    final b = q.parse('fuel 500 octnae card');
    expect(b.accountId, octane.id);
    expect(b.description, 'Fuel');
    // Short words must match exactly: "sbi" isn't "abi".
    expect(q.parse('abi lunch 100').description, contains('Abi'));
  });
}
