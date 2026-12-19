import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

DateTime d(int m, int day) => DateTime.utc(2026, m, day);
final today = d(12, 11);

NectarBook book() {
  Txn t(
    String id,
    DateTime date,
    num amt,
    String what, {
    String? cat,
    TxnType type = TxnType.expense,
    String acc = 'hdfc',
    String? party,
  }) => Txn(
    id: id,
    date: date,
    type: type,
    amount: rupeesToPaise(amt),
    accountId: acc,
    description: what,
    category: cat,
    partyId: party,
  );
  return NectarBook(
    startDate: d(10, 1),
    accounts: [
      Account(id: 'hdfc', name: 'HDFC Bank', kind: AccountKind.bank),
      Account(
        id: 'indus',
        name: 'IndusInd Legend CC',
        kind: AccountKind.creditCard,
      ),
    ],
    parties: [Party(id: 'p-sree', name: 'Sreehari')],
    txns: [
      t(
        'h1',
        d(10, 29),
        1950,
        'PDS - Server Cost - Hostinger',
        cat: 'Business',
      ),
      t(
        'h2',
        d(12, 2),
        1950,
        'Hostinger PDS Monthly to Hrithik',
        cat: 'Business',
      ),
      t('l1', d(12, 2), 302, 'Lunch - IBM Wayfinder Visit', cat: 'Food'),
      t('u1', d(11, 27), 200, 'Uber Driver - Additional', cat: 'Travel'),
      t('m1', d(11, 25), 10000, '2.5D modelling to Mahesh'),
      t('m2', d(11, 13), 25000, '2.5D modelling to Mahesh'),
      t(
        's1',
        d(11, 7),
        20000,
        'Advance Payment',
        type: TxnType.lent,
        party: 'p-sree',
      ),
      t('g1', d(11, 11), 2122.94, 'Gridnovatech domain purchase', acc: 'indus'),
      t('z1', d(11, 20), 450, 'Swiggy order', cat: 'Food'),
    ],
  );
}

List<String> ids(SearchResult<Txn> r, {bool maybe = false}) => [
  for (final h in maybe ? r.maybe : r.exact) h.item.id,
];

void main() {
  final b = book();
  SearchResult<Txn> s(String q) => searchTxns(b, q, today: today);

  test('letter-for-letter matches come first', () {
    final r = s('hostinger');
    expect(ids(r), ['h2', 'h1']..sort((a, b) => 0));
    expect(r.maybe, isEmpty);
    expect(ids(s('gridnova')), ['g1']); // part of "gridnovatech"
  });

  test('close spellings: "hostingr", "mahessh", "sreehri"', () {
    expect(ids(s('hostingr'), maybe: true).toSet(), {'h1', 'h2'});
    expect(s('hostingr').maybe.first.why.single, 'Close to "Hostinger"');
    expect(ids(s('mahessh'), maybe: true).toSet(), {'m1', 'm2'});
    expect(ids(s('sreehri'), maybe: true), ['s1']);
  });

  test('related words: "food" finds lunch and Swiggy, "cab" finds Uber', () {
    final food = s('food');
    expect(ids(food).toSet(), {'l1', 'z1'}); // category Food is exact
    final cab = s('cab');
    expect(ids(cab, maybe: true), ['u1']);
    expect(cab.maybe.single.why.single, '"Uber" for "cab"');
    expect(ids(s('server'), maybe: false), ['h1']);
    expect(ids(s('server'), maybe: true).toSet(), {'h2', 'g1'});
  });

  test('amounts and dates are understood', () {
    final r = s('10k mahesh');
    expect(ids(r), ['m1']);
    expect(r.query.understood.single.label, '₹10,000');
    expect(ids(s('mahesh nov')).toSet(), {'m1', 'm2'});
    expect(ids(s('2 dec')).toSet(), {'h2', 'l1'});
    expect(ids(s('dec 2 lunch')), ['l1']);
    expect(ids(s('over 10k')).toSet(), {'m2', 's1'});
    expect(ids(s('under 500')).toSet(), {'l1', 'u1', 'z1'});
    expect(ids(s('lent')), ['s1']);
    expect(ids(s('last month')).length, 6); // November
    expect(s('2,000-3,000').exact.single.item.id, 'g1');
  });

  test('quotes mean exactly that phrase', () {
    expect(ids(s('"to mahesh"')).toSet(), {'m1', 'm2'});
    expect(ids(s('"mahesh to"')), isEmpty);
  });

  test('closing a chip takes its words out of the query', () {
    final r = s('mahesh 10k nov');
    final chip = r.query.understood.firstWhere((u) => u.label == '₹10,000');
    expect(withoutPart('mahesh 10k nov', chip), 'mahesh nov');
  });
}
