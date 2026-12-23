import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

String status(int row) => '=IF(D$row="","","Pending")';

/// A Plan tab like the Personal Finance sheet's: monthly limit on top, then
/// category limits (A-B) beside recurring payments (D-K) and two formula
/// columns (L-M).
List<List<Object?>> planGrid() => [
  ['Monthly Limit', 50000],
  [],
  [
    'Category',
    'Limit',
    null,
    'Recurring Payment',
    'Match Word',
    'Amount',
    'Day',
    'Account',
    'Type',
    'Category',
    'Entity',
    'Status',
    'Last Logged',
  ],
  [
    'Food',
    8000,
    null,
    'Phone bill',
    'Airtel',
    499,
    5,
    'HDFC Bank',
    'Expense',
    'Bills',
    'Personal',
    status(4),
    null,
  ],
  [
    'Travel',
    3000,
    null,
    'Gym',
    'Cult',
    1500,
    1,
    'HDFC Bank',
    'Expense',
    'Health',
    'Personal',
    status(5),
    null,
  ],
  [null, null, null, null, null, null, null, null, null, null, null, status(6)],
  [null, null, null, 'Expected Total', null, '=SUM(F4:F6)'],
];

NectarBook book() => NectarBook(
  startDate: DateTime.utc(2026, 10),
  accounts: [Account(id: 'hdfc', name: 'HDFC Bank', kind: AccountKind.bank)],
  categories: [
    Category('Food', monthlyLimit: rupeesToPaise(8000)),
    Category('Travel', monthlyLimit: rupeesToPaise(3000)),
    Category('Bills'),
    Category('Health'),
  ],
  monthlyLimit: rupeesToPaise(50000),
  recurring: [
    Recurring(
      id: 'r-phone',
      name: 'Phone bill',
      matchWords: ['Airtel'],
      amount: rupeesToPaise(499),
      dayOfMonth: 5,
      accountId: 'hdfc',
      type: TxnType.expense,
      category: 'Bills',
      entity: 'Personal',
    ),
    Recurring(
      id: 'r-gym',
      name: 'Gym',
      matchWords: ['Cult'],
      amount: rupeesToPaise(1500),
      dayOfMonth: 1,
      accountId: 'hdfc',
      type: TxnType.expense,
      category: 'Health',
      entity: 'Personal',
    ),
  ],
);

List<TabAdapter> adapters(NectarBook b) => [
  LimitsAdapter(b),
  RecurringAdapter(b),
];

void main() {
  test('first sync labels both tables, each with its own id column', () async {
    final sheets = MemorySheets({'Plan': TabSnapshot('Plan', planGrid())});
    final b = book();
    final run = await syncSheet(sheets, adapters(b), {});
    expect(run.incoming, isEmpty);
    expect(run.states.keys, {'Plan limits', 'Plan recurring'});
    final g = sheets.grids['Plan']!;
    expect(g[2][2], 'Limit ID');
    expect(g[2][13], 'Nectar ID');
    expect(g[3][2], 'limit:Food');
    expect(g[3][13], 'r-phone');
    expect(g[4][13], 'r-gym');
    expect(sheets.hidden['Plan'], {2, 13});
    // The formulas and the other table are untouched.
    expect(g[3][11], status(4));
    expect(g[3][0], 'Food');
  });

  test(
    'a recurring payment added in Nectar goes below, beside nothing',
    () async {
      final sheets = MemorySheets({'Plan': TabSnapshot('Plan', planGrid())});
      var b = book();
      var run = await syncSheet(sheets, adapters(b), {});
      b.recurring.add(
        Recurring(
          id: 'r-sip',
          name: 'SIP',
          matchWords: ['SIP', 'Mutual fund'],
          amount: rupeesToPaise(2000),
          dayOfMonth: 7,
          accountId: 'hdfc',
          type: TxnType.expense,
          category: 'Bills',
          entity: 'Personal',
        ),
      );
      run = await syncSheet(sheets, adapters(b), run.states);
      final g = sheets.grids['Plan']!;
      expect(g[5][3], 'SIP');
      expect(g[5][4], 'SIP, Mutual fund');
      expect(g[5][13], 'r-sip');
      expect(g[5][11], '=IF(D6="","","Pending")', reason: 'its Status formula');
      expect(g[5][0], isNull, reason: 'no limit invented beside it');
    },
  );

  test(
    'a recurring payment deleted in Nectar clears only its own cells',
    () async {
      final sheets = MemorySheets({'Plan': TabSnapshot('Plan', planGrid())});
      final b = book();
      var run = await syncSheet(sheets, adapters(b), {});
      b.recurring.removeWhere((r) => r.id == 'r-phone');
      run = await syncSheet(sheets, adapters(b), run.states);
      final g = sheets.grids['Plan']!;
      expect(g.length, 7, reason: 'no row deleted');
      expect(g[3][0], 'Food');
      expect(g[3][1], 8000);
      expect(g[3][2], 'limit:Food');
      expect(g[3][3], isNull);
      expect(g[3][13], isNull);
      expect(g[4][3], 'Gym');
    },
  );

  test('a limit changed in the sheet comes back to approve', () async {
    final sheets = MemorySheets({'Plan': TabSnapshot('Plan', planGrid())});
    final b = book();
    var run = await syncSheet(sheets, adapters(b), {});
    sheets.grids['Plan']![3][1] = 9000;
    sheets.grids['Plan']![0][1] = 55000;
    sheets.grids['Plan']![4][5] = 1800;
    run = await syncSheet(sheets, adapters(b), run.states);
    final byTitle = {for (final c in run.incoming) c.title: c};
    expect(byTitle.keys, containsAll(['Monthly Limit: 55000']));
    final limit = run.incoming.firstWhere((c) => c.id == 'limit:Food');
    expect(limit.stateKey, 'Plan limits');
    expect((limit.parsed!.record as Category).monthlyLimit, 900000);
    final gym = run.incoming.firstWhere((c) => c.id == 'r-gym');
    expect(gym.stateKey, 'Plan recurring');
    expect((gym.parsed!.record as Recurring).amount, 180000);
    final monthly = run.incoming.firstWhere(
      (c) => c.id == 'fixed:Monthly Limit',
    );
    expect((monthly.parsed!.record as FixedValue).value, 5500000);
  });

  test('the monthly limit changed in Nectar is written to B1', () async {
    final sheets = MemorySheets({'Plan': TabSnapshot('Plan', planGrid())});
    final b = book();
    var run = await syncSheet(sheets, adapters(b), {});
    b.monthlyLimit = rupeesToPaise(60000);
    run = await syncSheet(sheets, adapters(b), run.states);
    expect(run.incoming, isEmpty);
    expect(sheets.grids['Plan']![0][1], 60000);
  });

  test('a recurring row with an unknown account is flagged, not taken', () {
    final b = book();
    final p = RecurringAdapter(b).parse({
      'Recurring Payment': 'Rent',
      'Amount': 20000,
      'Day': 3,
      'Account': 'Kotak',
      'Type': 'Expense',
    });
    expect(p.ok, isFalse);
    expect(p.issues.single, 'No account called "Kotak"');
  });
}
