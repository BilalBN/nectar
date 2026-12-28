import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

/// Words on one line of a made-up card statement, laid out at x positions.
List<PdfWord> line(double y, List<(double, String)> cells, {int page = 1}) => [
  for (final (x, t) in cells) PdfWord(page, x, x + t.length * 4.5, y, y + 6, t),
];

/// Right-aligned money ending at x 520.
(double, String) money(String s) => (520 - s.length * 4.5, s);

void main() {
  test('rows with DR and CR after the amount, totals printed above', () {
    final words = [
      ...line(60, [
        (40, 'Statement'),
        (90, 'for'),
        (110, 'Card'),
        (140, 'XX4321'),
      ]),
      ...line(80, [(40, 'Purchases'), money('1,700.50')]),
      ...line(95, [(40, 'Payments'), money('5,000.00')]),
      ...line(140, [
        (40, '02/03/2026'),
        (100, 'GROCER'),
        (140, 'MART'),
        money('1,200.50'),
        (525, 'DR'),
      ]),
      ...line(157, [
        (40, '05/03/2026'),
        (100, 'PAYMENT'),
        (145, 'RECEIVED'),
        money('5,000.00'),
        (525, 'CR'),
      ]),
      ...line(174, [
        (40, '09/03/2026'),
        (100, 'CAFE'),
        (130, 'ONE,'),
        money('500.00'),
        (525, 'DR'),
      ]),
      // The description runs onto the next line.
      ...line(182, [(100, 'BANGALORE')]),
    ];
    final st = readPdfStatement(words);
    expect(st.isCard, isTrue);
    expect(st.totalsChecked, isTrue);
    expect(st.addsUp, isTrue);
    expect(st.lines.map((l) => l.amount), [-120050, 500000, -50000]);
    expect(st.lines.last.narration, 'CAFE ONE, BANGALORE');
    expect(st.totalOut, 170050);
    expect(st.totalIn, 500000);
    expect(st.last4, '4321');
  });

  test('rupee sign as a letter and a "+" before credits', () {
    final words = [
      ...line(60, [(40, 'Total'), (70, 'spends'), (110, 'C310.00')]),
      ...line(75, [(40, 'Payments'), (110, 'C900.00')]),
      ...line(120, [
        (40, '14/03/2026|'),
        (95, '10:15'),
        (130, 'UPI-TEA'),
        (166, 'STALL'),
        (480, 'C'),
        (490, '10.00'),
      ]),
      ...line(137, [
        (40, '15/03/2026|'),
        (95, '08:00'),
        (130, 'BILL'),
        (155, 'PAYMENT'),
        (470, '+'),
        (480, 'C'),
        (490, '900.00'),
      ]),
      ...line(154, [
        (40, '16/03/2026|'),
        (95, '21:40'),
        (130, 'UPI-FUEL'),
        (480, 'C300.00'),
      ]),
    ];
    final st = readPdfStatement(words);
    expect(st.lines.map((l) => l.amount), [-1000, 90000, -30000]);
    expect(st.lines.first.narration, 'UPI-TEA STALL');
    expect(st.totalsChecked, isTrue);
  });

  test('a category column beside the description stays out of it', () {
    final words = [
      ...line(60, [
        (40, 'MR'),
        (55, 'ASHA'),
        (80, 'RAO'),
        (120, 'ASHA'),
        (145, 'RAO'),
      ]),
      ...line(70, [(40, 'Total'), (70, '650.00')]),
      ...line(140, [
        (40, '09/03/2026'),
        (100, 'CAFE'),
        (130, 'ONE'),
        (300, 'RESTAURANTS'),
        (420, '4'),
        money('650.00'),
        (525, 'DR'),
      ]),
      ...line(148, [(300, 'AND'), (320, 'BARS')]),
      ...line(120, [
        (40, '01/03/2026'),
        (100, 'LATE'),
        money('0.00'),
        (525, 'DR'),
      ]),
    ];
    final st = readCardStatement(words)!;
    expect(st.lines.first.narration, 'LATE');
    expect(st.lines.last.narration, 'CAFE ONE');
    expect(st.holder, 'ASHA RAO');
  });

  test('without printed totals it still reads, but asks you to look', () {
    final words = [
      ...line(140, [
        (40, '02/03/2026'),
        (100, 'SHOP'),
        money('120.00'),
        (525, 'DR'),
      ]),
      ...line(157, [
        (40, '03/03/2026'),
        (100, 'SHOP'),
        money('80.00'),
        (525, 'DR'),
      ]),
    ];
    final st = readCardStatement(words)!;
    expect(st.lines, hasLength(2));
    expect(st.totalsChecked, isFalse);
    expect(st.addsUp, isFalse);
    expect(st.warnings, isNotEmpty);
  });

  test('a bill payment on a card is a transfer from the usual account', () {
    final b = NectarBook(
      startDate: day(1),
      accounts: [hdfcBank, hdfcCard],
      parties: [],
      categories: [],
      entities: ['Personal'],
      txns: [txn(TxnType.transfer, 4000, hdfcBank, to: hdfcCard, date: day(3))],
    );
    final d = suggestEntry(
      b.quickEntry(clock: () => day(30)),
      b,
      hdfcCard,
      StatementLine(
        index: 0,
        date: day(20),
        narration: 'PAYMENT RECEIVED 000XYZ',
        amount: 500000,
      ),
    );
    expect(d.type, TxnType.transfer);
    expect(d.accountId, hdfcBank.id);
    expect(d.toAccountId, hdfcCard.id);
  });

  test('a top-up and its charge in Nectar are one row on the statement', () {
    final b = NectarBook(
      startDate: day(1),
      accounts: [hdfcBank, hdfcCard],
      parties: [],
      categories: [],
      entities: ['Personal'],
      txns: [
        txn(
          TxnType.expense,
          930,
          hdfcCard,
          date: day(10),
          description: 'Wallet load charge',
        ),
        txn(
          TxnType.expense,
          30000,
          hdfcCard,
          date: day(10),
          description: 'Wallet top-up',
        ),
      ],
    );
    final st = ReadStatement(
      lines: [
        StatementLine(
          index: 0,
          date: day(10),
          narration: 'WALLET PP, BENGALURU',
          amount: -3093000,
        ),
      ],
      headers: const ['Date', 'Details', 'Amount'],
      roles: const [ColumnRole.date, ColumnRole.description, ColumnRole.amount],
      isCard: true,
      totalsChecked: true,
    );
    final r = reconcile(b, hdfcCard.id, st);
    expect(r.of(FindingKind.combined), hasLength(1));
    expect(r.of(FindingKind.combined).first.txns, hasLength(2));
    expect(r.of(FindingKind.amountDiffers), isEmpty);
    expect(r.of(FindingKind.extra), isEmpty);
  });
}
