import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

const head = [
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

NectarBook book() => NectarBook(
  startDate: DateTime.utc(2026, 10),
  accounts: [Account(id: 'hdfc', name: 'HDFC Bank', kind: AccountKind.bank)],
  categories: [Category('Food')],
  txns: [
    for (final (id, amt) in [('t1', 250), ('t2', 90)])
      Txn(
        id: id,
        date: DateTime.utc(2026, 10, 2),
        type: TxnType.expense,
        amount: rupeesToPaise(amt.toDouble()),
        accountId: 'hdfc',
        description: 'Lunch $id',
        category: 'Food',
        entity: 'Personal',
      ),
  ],
);

List<List<Object?>> grid(NectarBook b) {
  final a = LogAdapter(b);
  return [
    head,
    for (final t in b.txns) [for (final h in head) toCell(a.toCells(t)[h])],
  ];
}

void main() {
  test(
    'a Bill column is added and filled; typing in it changes nothing',
    () async {
      final b = book();
      final bills = <String, Object?>{
        't1': '=HYPERLINK("https://x/1","bill.jpg")',
      };
      final sheets = MemorySheets({'Log': TabSnapshot('Log', grid(b))});
      LogAdapter adapter() => LogAdapter(b, bill: (t) => bills[t.id]);

      var run = await syncSheet(sheets, [adapter()], {});
      final g = sheets.grids['Log']!;
      expect(g[0][11], idHeader);
      expect(g[0][12], 'Bill');
      expect(g[1][12], '=HYPERLINK("https://x/1","bill.jpg")');
      expect(g[2].length > 12 ? g[2][12] : null, isNull);
      expect(run.incoming, isEmpty);

      // A bill added later in Nectar shows up.
      bills['t2'] = 'receipt.pdf';
      run = await syncSheet(sheets, [adapter()], run.states);
      expect(g[2][12], 'receipt.pdf');

      // Typing over it in the sheet: put back, never brought in.
      g[1][12] = 'something else';
      run = await syncSheet(sheets, [adapter()], run.states);
      expect(run.incoming, isEmpty);
      expect(g[1][12], '=HYPERLINK("https://x/1","bill.jpg")');

      // A change to a real column still comes back, without Bill in it.
      g[1][3] = 300;
      run = await syncSheet(sheets, [adapter()], run.states);
      expect(run.incoming.single.differences.keys, ['Amount']);
    },
  );

  test('a new entry gets its bill in the new row', () async {
    final b = book();
    final sheets = MemorySheets({'Log': TabSnapshot('Log', grid(b))});
    var run = await syncSheet(sheets, [LogAdapter(b, bill: (_) => null)], {});
    b.txns.add(
      Txn(
        id: 't3',
        date: DateTime.utc(2026, 10, 3),
        type: TxnType.expense,
        amount: 5000,
        accountId: 'hdfc',
        description: 'Tea',
        category: 'Food',
        entity: 'Personal',
      ),
    );
    run = await syncSheet(sheets, [
      LogAdapter(b, bill: (t) => t.id == 't3' ? 'tea.jpg' : null),
    ], run.states);
    final g = sheets.grids['Log']!;
    expect(g[3][2], 'Tea');
    expect(g[3][12], 'tea.jpg');
    expect(run.incoming, isEmpty);
  });
}
