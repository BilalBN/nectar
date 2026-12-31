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

  test('who paid back: the person before it, or you', () {
    final q = reader();
    for (final (text, type) in [
      ('Sajan paid back 37895 sbi', TxnType.gotBack),
      ('sajan returned 2000', TxnType.gotBack),
      ('Sajan gave back 500 hdfc', TxnType.gotBack),
      ('paid back sajan 500', TxnType.repaid),
      ('i repaid sajan 1000', TxnType.repaid),
      ('returned to sajan 300', TxnType.repaid),
      ('repaid 500 to sajan', TxnType.repaid),
    ]) {
      final d = q.parse(text);
      expect(d.type, type, reason: text);
      expect(d.partyId, sajan.id, reason: text);
    }
  });

  Txn past(String desc) => Txn(
    id: newId(),
    date: DateTime.utc(2026, 11, 1),
    type: TxnType.expense,
    amount: 10000,
    accountId: hdfcBank.id,
    description: desc,
  );

  QuickEntry learned() => QuickEntry(
    accounts: allAccounts,
    parties: allParties,
    recurring: const [],
    history: [
      past('Movie at PVR'),
      past('Movie tickets'),
      past('Petrol i20'),
      past('Petrol for car'),
      past('Medicine'),
      past('Medicine for fever'),
      past('Lunch at Meghana'),
      past('Lunch with team'),
    ],
    clock: () => DateTime.utc(2026, 11, 26, 18),
  );

  test('a word one letter off a word you use is corrected and flagged', () {
    final q = learned();
    final a = q.parse('movei 200 hdfc');
    expect(a.description, 'Movie');
    expect(a.spellingFixed, ['Movei → Movie']);
    expect(a.toCheck, contains('description'));
    expect(q.parse('petorl 500').description, 'Petrol');
    expect(q.parse('Lucnh with team 300').description, 'Lunch with team');
    expect(q.parse('medicin 120').description, 'Medicine');
  });

  test('names, short words, capitals and new words are left alone', () {
    final q = learned();
    for (final text in [
      'Lunch at Hilite Mall 300', // a new word, nothing close
      'tea at IBM 20', // capitals: a name
      'move house 100', // short words are left alone
      'Petrol HP pump 500',
    ]) {
      final d = q.parse(text);
      expect(d.spellingFixed, isEmpty, reason: text);
    }
    // A word used only once isn't enough to correct towards.
    expect(q.parse('fevr medicine 50').description, 'Fevr medicine');
  });

  test('a card bill payment says which card', () {
    final q = reader();
    for (final text in [
      'Bill payment HDFC Rupay 9753 from hdfc bank',
      'HDFC rupay bill paid 9753 from hdfc bank',
      'paid hdfc rupay card bill 9753 from hdfc bank',
    ]) {
      final d = q.parse(text);
      expect(d.type, TxnType.transfer, reason: text);
      expect(d.toAccountId, hdfcCard.id, reason: text);
      expect(d.description, 'HDFC RuPay CC bill payment', reason: text);
    }
    // A real description stays as typed.
    final d = q.parse('Dad card bill share 2000 hdfc bank to hdfc rupay');
    expect(d.description, isNot('HDFC RuPay CC bill payment'));
  });
}
