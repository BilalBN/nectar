import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('companies', () {
    final c = Companies(
      groups: {'Gridnova': 'C4B'},
      renames: [CompanyRename(from: 'C4B', to: 'Gridnova', fromDate: day(15))],
    );

    test('a rename applies from its date only', () {
      expect(c.nameOn('C4B', day(14)), 'C4B');
      expect(c.nameOn('C4B', day(15)), 'Gridnova');
      expect(c.nameOn('CAX', day(20)), 'CAX');
      expect(c.isRetired('C4B', day(14)), isFalse);
      expect(c.isRetired('C4B', day(16)), isTrue);
    });

    test('Gridnova sits under C4B until C4B is replaced', () {
      expect(Companies(groups: {'Gridnova': 'C4B'}).groupOf('Gridnova'), 'C4B');
      expect(c.groupOf('Gridnova'), 'Gridnova');
      expect(c.groupOf('C4B'), 'Gridnova');
    });

    test('quick entry uses the new name after the date, history unchanged', () {
      final book = NectarBook(
        startDate: day(1),
        accounts: allAccounts,
        entities: ['Personal', 'CAX', 'C4B', 'Gridnova'],
        companies: c,
        txns: [
          txn(TxnType.expense, 100, hdfcBank, entity: 'C4B', date: day(2)),
        ],
      );
      final before = book
          .quickEntry(clock: () => day(10))
          .parse('domain 500 for c4b');
      final after = book
          .quickEntry(clock: () => day(20))
          .parse('domain 500 for c4b');
      expect(before.entity, 'C4B');
      expect(after.entity, 'Gridnova');
      expect(book.txns.single.entity, 'C4B');
      expect(book.entitiesOn(day(20)), isNot(contains('C4B')));
    });

    test('settings survive saving and syncing', () {
      final book = NectarBook(
        startDate: day(1),
        entities: ['Personal'],
        companies: c,
      );
      final back = bookFromJson(bookToJson(book));
      expect(back.companies.groups, {'Gridnova': 'C4B'});
      expect(back.companies.renames.single.fromDate, day(15));
    });
  });

  group('quick entry people', () {
    final book = NectarBook(
      startDate: day(1),
      accounts: allAccounts,
      parties: [
        ...allParties,
        Party(id: 'party-neethu', name: 'Neethu'),
        Party(id: 'party-firu', name: 'Firu'),
      ],
      entities: ['Personal', 'CAX'],
    );

    test('people you ate with aren\'t the party, and it\'s personal', () {
      final d = book
          .quickEntry(clock: () => day(7))
          .parse('food with firu and neethu 114 hdfc rupay');
      expect(d.type, TxnType.expense);
      expect(d.partyId, isNull);
      expect(d.mentionedPartyId, isNotNull);
      expect(d.entity, 'Personal');
    });

    test('money lent still names the person', () {
      final d = book
          .quickEntry(clock: () => day(7))
          .parse('lent 500 to neethu');
      expect(d.partyId, 'party-neethu');
    });

    test('archived accounts and people are not offered', () {
      final b = NectarBook(
        startDate: day(1),
        accounts: [hdfcBank, phonepe.copyWith(archived: true)],
        parties: [sajan.copyWith(archived: true)],
        txns: [txn(TxnType.expense, 50, phonepe, description: 'tea')],
      );
      final d = b.quickEntry(clock: () => day(7)).parse('tea 40');
      expect(d.accountId, isNot(phonepe.id));
      final back = bookFromJson(bookToJson(b));
      expect(back.accounts.last.archived, isTrue);
      expect(back.parties.single.archived, isTrue);
    });
  });

  group('claims', () {
    NectarBook book() => NectarBook(
      startDate: day(1),
      accounts: allAccounts,
      parties: allParties,
      entities: ['Personal', 'CAX', 'C4B', 'Gridnova'],
      companies: Companies(groups: {'Gridnova': 'C4B'}),
      txns: [
        txn(
          TxnType.expense,
          300,
          hdfcBank,
          entity: 'CAX',
          claim: Claim.toClaim,
          date: day(3),
        ),
        txn(
          TxnType.expense,
          200,
          hdfcBank,
          entity: 'CAX',
          claim: Claim.claimed,
          date: day(4),
        ),
        txn(
          TxnType.expense,
          1000,
          hdfcCard,
          entity: 'C4B',
          claim: Claim.toClaim,
          date: day(5),
        ),
        txn(
          TxnType.expense,
          500,
          hdfcCard,
          entity: 'Gridnova',
          claim: Claim.received,
          date: day(6),
        ),
        txn(TxnType.expense, 99, hdfcCard, entity: 'Personal', date: day(6)),
      ],
    );

    test('grouped by company heading with stage totals', () {
      final g = claimsByCompany(book());
      expect([for (final x in g) x.heading], ['C4B', 'CAX']);
      final c4b = g.first;
      expect(c4b.toClaim, rupeesToPaise(1000));
      expect(c4b.received, rupeesToPaise(500));
      expect(c4b.byCompany(), {
        'C4B': rupeesToPaise(1000),
        'Gridnova': rupeesToPaise(500),
      });
      final caxClaims = g.last;
      expect(caxClaims.outstanding, rupeesToPaise(500));
      expect(caxClaims.party!.id, cax.id);
      expect(caxClaims.owed, isNotNull);
    });

    test('a date range and stages narrow it down', () {
      final g = claimsByCompany(
        book(),
        from: day(4),
        to: day(5),
        stages: {Claim.toClaim},
      );
      expect(g.single.heading, 'C4B');
      expect(g.single.entries.single.txn.amount, rupeesToPaise(1000));
    });

    test('spending by category, refunds taken off', () {
      final b = NectarBook(
        startDate: day(1),
        accounts: allAccounts,
        txns: [
          txn(TxnType.expense, 500, hdfcBank, category: 'Food and Dining'),
          txn(
            TxnType.expense,
            300,
            hdfcBank,
            category: 'Clothing and Footwear',
          ),
          txn(TxnType.refund, 100, hdfcBank, category: 'Clothing and Footwear'),
          txn(
            TxnType.expense,
            50,
            hdfcBank,
            category: 'Food and Dining',
            date: day(1, 12),
          ),
        ],
      );
      final s = spendByCategory(b, day(1), day(30));
      expect(s.first.category, 'Food and Dining');
      expect(s.last.amount, rupeesToPaise(200));
    });

    test('clearer categories are suggested for old shopping entries', () {
      final b = NectarBook(
        startDate: day(1),
        accounts: allAccounts,
        categories: [
          for (final c in [
            'Shopping and Personal Care',
            'Clothing and Footwear',
            'Cosmetics and Grooming',
          ])
            Category(c),
        ],
        txns: [
          txn(
            TxnType.expense,
            900,
            hdfcBank,
            description: 'Myntra shoes',
            category: 'Shopping and Personal Care',
          ),
          txn(
            TxnType.expense,
            300,
            hdfcBank,
            description: 'Sunscreen and shampoo',
            category: 'Shopping and Personal Care',
          ),
          txn(
            TxnType.expense,
            300,
            hdfcBank,
            description: 'Gift box',
            category: 'Shopping and Personal Care',
          ),
        ],
      );
      final s = suggestCategoryChanges(b);
      expect(
        {for (final x in s) x.txn.description: x.to},
        {
          'Myntra shoes': 'Clothing and Footwear',
          'Sunscreen and shampoo': 'Cosmetics and Grooming',
        },
      );
    });
  });
}
