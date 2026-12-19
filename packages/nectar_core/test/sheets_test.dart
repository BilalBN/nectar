import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

DateTime d(int m, int day) => DateTime.utc(2026, m, day);
num s(DateTime x) => dateToSerial(x);

const logHead = [
  'Date',
  'Type',
  'Description',
  'Amount',
  'Account',
  'Category',
  'Entity',
  'Reimbursable',
  'Party',
  'To Account',
  'Notes',
];

NectarBook personal() => NectarBook(
  startDate: d(10, 1),
  accounts: [
    Account(id: 'hdfc', name: 'HDFC Bank', kind: AccountKind.bank),
    Account(id: 'cash', name: 'Cash', kind: AccountKind.cash),
  ],
  categories: [Category('Food'), Category('Travel')],
  txns: [
    Txn(
      id: 't1',
      date: d(10, 2),
      type: TxnType.expense,
      amount: rupeesToPaise(250),
      accountId: 'hdfc',
      description: 'Lunch',
      category: 'Food',
      entity: 'Personal',
    ),
    Txn(
      id: 't2',
      date: d(10, 3),
      type: TxnType.expense,
      amount: rupeesToPaise(1200),
      accountId: 'cash',
      description: 'Cab',
      category: 'Travel',
      entity: 'Personal',
    ),
  ],
);

MemorySheets logSheet(List<List<Object?>> rows) => MemorySheets({
  'Log': TabSnapshot('Log', [logHead, ...rows]),
});

Future<SheetRun> sync(
  MemorySheets m,
  NectarBook b,
  Map<String, TabState> st,
) async {
  final run = await syncSheet(m, [LogAdapter(b)], st);
  st.addAll(run.states);
  return run;
}

void main() {
  test(
    'first sync labels matching rows, hides the id column, then settles',
    () async {
      final m = logSheet([
        [s(d(10, 2)), 'Expense', 'Lunch', 250, 'HDFC Bank', 'Food', 'Personal'],
        [s(d(10, 3)), 'Expense', 'Cab', 1200, 'Cash', 'Travel', 'Personal'],
      ]);
      final st = <String, TabState>{};
      final b = personal();
      final run = await sync(m, b, st);
      expect(run.incoming, isEmpty);
      expect(run.added, 0);
      final g = m.grids['Log']!;
      expect(g[0][11], idHeader);
      expect(m.hidden['Log'], {11});
      expect({g[1][11], g[2][11]}, {'t1', 't2'});

      final again = await sync(m, b, st);
      expect(again.written + again.added + again.removed, 0);
      expect(again.incoming, isEmpty);
    },
  );

  test(
    'new in Nectar goes to the sheet; new in the sheet waits for you',
    () async {
      final b = personal();
      final m = logSheet([
        [s(d(10, 2)), 'Expense', 'Lunch', 250, 'HDFC Bank', 'Food', 'Personal'],
        [
          s(d(10, 5)),
          'Expense',
          'Snacks',
          '=40+60',
          'Cash',
          'Food',
          'Personal',
        ],
        [s(d(10, 6)), 'Expense', 'Mystery', 10, 'Paytm', 'Food', 'Personal'],
      ]);
      final st = <String, TabState>{};
      final run = await sync(m, b, st);
      expect(run.added, 1); // the cab
      final added = run.incoming
          .where((c) => c.kind == ChangeKind.added)
          .toList();
      expect(added, hasLength(2));
      final snacks = added.firstWhere((c) => c.title.contains('Snacks'));
      expect(snacks.parsed!.ok, isTrue);
      expect((snacks.parsed!.record as Txn).amount, rupeesToPaise(100));
      final bad = added.firstWhere((c) => c.title.contains('Mystery'));
      expect(bad.parsed!.issues.single, contains('Paytm'));
      expect(m.grids['Log']!.last[2], 'Cab');

      // Approve the snacks: it's in Nectar now, so the row just gets its id.
      b.txns.add(snacks.parsed!.record as Txn);
      // Ignore the mystery row.
      st['Log']!.ignored.add(bad.canon);
      final next = await sync(m, b, st);
      expect(next.incoming, isEmpty);
      expect(
        m.grids['Log']!.any((r) => r.length > 11 && r[11] == skipId),
        isTrue,
      );
    },
  );

  test(
    'changed in the sheet asks; changed in Nectar writes; both: you pick',
    () async {
      final b = personal();
      final m = logSheet([
        [s(d(10, 2)), 'Expense', 'Lunch', 250, 'HDFC Bank', 'Food', 'Personal'],
        [s(d(10, 3)), 'Expense', 'Cab', 1200, 'Cash', 'Travel', 'Personal'],
      ]);
      final st = <String, TabState>{};
      await sync(m, b, st);

      m.grids['Log']![1][3] = 300; // lunch was 300 in the sheet
      b.txns[1] = b.txns[1].copyWith(
        amount: rupeesToPaise(1500),
      ); // cab in Nectar
      var run = await sync(m, b, st);
      expect(m.grids['Log']![2][3], 1500);
      final lunch = run.incoming.single;
      expect(lunch.kind, ChangeKind.changed);
      expect(lunch.differences['Amount'], ('250', '300'));

      // Still waiting until you decide.
      run = await sync(m, b, st);
      expect(run.incoming, hasLength(1));

      // Keep Nectar's: the sheet is put back.
      st['Log']!.force.add('t1');
      run = await sync(m, b, st);
      expect(run.incoming, isEmpty);
      expect(m.grids['Log']![1][3], 250);

      // Both change the same entry.
      m.grids['Log']![1][2] = 'Lunch with team';
      b.txns[0] = b.txns[0].copyWith(description: 'Lunch (office)');
      run = await sync(m, b, st);
      expect(run.incoming.single.kind, ChangeKind.both);
    },
  );

  test(
    'deleted in Nectar is deleted in the sheet; deleted in the sheet asks',
    () async {
      final b = personal();
      final m = logSheet([
        [s(d(10, 2)), 'Expense', 'Lunch', 250, 'HDFC Bank', 'Food', 'Personal'],
        [s(d(10, 3)), 'Expense', 'Cab', 1200, 'Cash', 'Travel', 'Personal'],
      ]);
      final st = <String, TabState>{};
      await sync(m, b, st);
      b.txns.removeWhere((t) => t.id == 't1');
      var run = await sync(m, b, st);
      expect(run.removed, 1);
      expect(m.grids['Log']!.length, 2);

      m.grids['Log']!.removeAt(1); // you delete the cab row
      run = await sync(m, b, st);
      expect(run.incoming.single.kind, ChangeKind.removed);
      expect(run.incoming.single.id, 't2');
    },
  );

  test(
    'tracker: new rows go above TOTAL, with the formulas copied down',
    () async {
      final book = NectarBook(startDate: d(10, 1));
      book.business.accounts.add(
        BizAccount(
          id: 'bacc-a',
          name: 'Antcep - Current',
          ownership: Ownership.company,
        ),
      );
      final head = [
        'Account Nickname',
        'Account Holder',
        'Ownership',
        'Mainly Used For',
        'Bank / UPI',
        'Last 4 Digits',
        'Tracked Balance',
      ];
      final m = MemorySheets({
        'Accounts': TabSnapshot('Accounts', [
          ['Accounts'],
          [],
          [],
          head,
          ['Antcep - Current', null, 'Company', null, null, null, '=G5*2'],
          ['TOTAL', null, null, null, null, null, '=SUM(G5:G5)'],
        ]),
      });
      book.business.accounts.add(
        BizAccount(
          id: 'bacc-k',
          name: 'Kotak',
          ownership: Ownership.thirdParty,
        ),
      );
      final st = <String, TabState>{};
      final run = await syncSheet(m, [
        AccountsAdapter(TrackerContext(book)),
      ], st);
      expect(run.added, 1);
      final g = m.grids['Accounts']!;
      expect(g[5][0], 'Kotak');
      expect(g[5][2], 'Third-party');
      expect(g[5][6], '=G6*2');
      expect(g[6][0], 'TOTAL');
      st.addAll(run.states);
      final again = await syncSheet(m, [
        AccountsAdapter(TrackerContext(book)),
      ], st);
      expect(again.written + again.added + again.incoming.length, 0);
    },
  );

  test(
    'tracker rows settled with the bank are removed and the bank entries added',
    () async {
      final book = NectarBook(
        startDate: d(9, 1),
        accounts: [
          Account(id: 'hdfc', name: 'HDFC Bank', kind: AccountKind.bank),
        ],
      );
      final b = book.business;
      b.accounts.add(
        BizAccount(
          id: 'bacc-h',
          name: 'Bilal - HDFC Savings',
          ledgerAccountId: 'hdfc',
        ),
      );
      b.projects.add(Project(id: 'ibm', code: 'IBM-007', name: 'Kiosk'));
      b.vendors.add(Vendor(id: 'mahesh', name: 'Mahesh'));
      b.payments.add(
        VendorPayment(
          id: 'vp1',
          projectId: 'ibm',
          date: d(10, 19),
          vendorId: 'mahesh',
          base: rupeesToPaise(40000),
          accountId: 'bacc-h',
        ),
      );
      book.txns.addAll([
        Txn(
          id: 'm1',
          date: d(10, 19),
          type: TxnType.expense,
          amount: rupeesToPaise(15000),
          accountId: 'hdfc',
          description: 'Mahesh IBM',
        ),
        Txn(
          id: 'm2',
          date: d(11, 13),
          type: TxnType.expense,
          amount: rupeesToPaise(25000),
          accountId: 'hdfc',
          description: 'Paid Mahesh',
        ),
      ]);
      final head = [
        'Project ID',
        'Date',
        'Vendor',
        'Line Item',
        'Milestone / Ref',
        '% of Line',
        'Base Override',
        'Base Used',
        'TDS %',
        'Paid From Account',
        'Vendor Invoice #',
        'Notes',
      ];
      final m = MemorySheets({
        'Vendor Payments': TabSnapshot('Vendor Payments', [
          [],
          [],
          [],
          head,
          [
            'IBM-007',
            s(d(10, 19)),
            'Mahesh',
            null,
            null,
            null,
            40000,
            '=G5',
            0,
            'Bilal - HDFC Savings',
          ],
        ]),
      });
      final g = settleGroups(book).single;
      applySettle(book, planSettle(book, g));
      final run = await syncSheet(m, [
        PaymentsAdapter(TrackerContext(book)),
      ], {});
      expect(run.removed, 1);
      expect(run.added, 2);
      final rows = m.grids['Vendor Payments']!.skip(4).toList();
      expect([for (final r in rows) r[6]], [15000, 25000]);
      expect([
        for (final r in rows) r[9],
      ], everyElement('Bilal - HDFC Savings'));
      // The formula was copied down (Sheets renumbers it when rows move).
      expect(rows.first[7], startsWith('=G'));
    },
  );
}
