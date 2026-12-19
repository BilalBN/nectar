import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

/// Lays words out like a bank PDF: [cols] are x positions, rows 17pt apart.
/// Each row is a list of (column, text); a column of -1 means "wrapped
/// description line".
List<PdfWord> page(
  int p,
  List<List<(double, String)>> rows, {
  double top = 100,
}) {
  final out = <PdfWord>[];
  for (var r = 0; r < rows.length; r++) {
    final y = top + r * 17;
    for (final (x, text) in rows[r]) {
      out.add(PdfWord(p, x, x + text.length * 4.5, y, y + 6, text));
    }
  }
  return out;
}

// Column positions of a made-up bank layout. Money is right-aligned at the
// end of its heading.
const dateX = 30.0, descX = 70.0, refX = 290.0;
double right(double headEnd, String s) => headEnd - s.length * 4.5;

List<(double, String)> row(
  String date,
  String desc,
  String? out,
  String? inn,
  String bal,
) => [
  (dateX, date),
  (descX, desc),
  (refX, '0000123456789'),
  if (out != null) (right(470, out), out),
  if (inn != null) (right(536, inn), inn),
  (right(625, bal), bal),
];

final header = <(double, String)>[
  (40, 'Date'),
  (144, 'Narration'),
  (284, 'Chq./Ref.No.'),
  (405, 'Withdrawal'),
  (449, 'Amt.'),
  (491, 'Deposit'),
  (519, 'Amt.'),
  (565, 'Closing'),
  (599, 'Balance'),
];

void main() {
  group('reading values', () {
    test('money as banks print it', () {
      expect(parseMoneyCell('17,042.00')!.value, 1704200);
      expect(parseMoneyCell('1,00,000.00')!.value, 10000000);
      expect(parseMoneyCell('1,500.00 Cr')!.side, 'cr');
      expect(parseMoneyCell('(250.00)')!.value, -25000);
      expect(parseMoneyCell('0000026544712152', strict: true), isNull);
      expect(parseMoneyCell('UPI-CRED'), isNull);
    });

    test('dates, day first', () {
      expect(parseStatementDate('01/06/26'), DateTime.utc(2026, 6, 1));
      expect(parseStatementDate('07-11-2026'), DateTime.utc(2026, 11, 7));
      expect(parseStatementDate('01-Jun-2026'), DateTime.utc(2026, 6, 1));
      expect(parseStatementDate('2026-06-01'), DateTime.utc(2026, 6, 1));
      expect(parseStatementDate('31/02/26'), isNull);
      expect(parseStatementDate('0000123'), isNull);
    });

    test('headings name their columns', () {
      expect(
        rolesForHeadings([
          'Txn Date',
          'Value Date',
          'Description',
          'Debit',
          'Credit',
          'Balance',
        ]),
        [
          ColumnRole.date,
          ColumnRole.valueDate,
          ColumnRole.description,
          ColumnRole.debit,
          ColumnRole.credit,
          ColumnRole.balance,
        ],
      );
    });

    test('narrations become short descriptions', () {
      expect(
        cleanNarration(
          'UPI-IYERS CAFE-MAB.037348038480026@AXISBANK-UTIB0000100-029873991217-COFFEE',
        ),
        'Iyers Cafe - coffee',
      );
      expect(
        cleanNarration(
          'NEFT DR-SBIN0010592-VINOD V T-NETBANK, MUM-HDFCH01382199596-KADAM WORK',
        ),
        'Vinod V T - kadam work',
      );
      expect(
        cleanNarration('ACH D- BOI EMI COLLECTION-98811DF704A299'),
        'Boi Emi Collection',
      );
    });
  });

  group('PDF statements', () {
    final words = [
      // Letterhead above the table, then the header.
      ...page(0, [
        [(30, 'Statement'), (90, 'of'), (110, 'account')],
      ], top: 40),
      ...page(0, [header], top: 80),
      ...page(0, [
        row(
          '01/11/26',
          'UPI-CAFE ONE-CAFE@OKAXIS-COFFEE',
          '120.00',
          null,
          '9,880.00',
        ),
        row(
          '02/11/26',
          'SALARY CREDIT ACME LTD',
          null,
          '50,000.00',
          '59,880.00',
        ),
        row(
          '03/11/26',
          'IMPS-1234-ME-HDFC-CREDIT CARD',
          '20,000.00',
          null,
          '39,880.00',
        ),
        [(descX, 'PAYMENT')],
      ]),
      // Page 2 has no header: its letterhead sits above where the header
      // was, and the table goes on.
      ...page(1, [
        [(30, 'Page'), (60, '2')],
      ], top: 40),
      ...page(1, [
        row(
          '05/11/26',
          'UPI-GROCER-GROCER@YBL-VEG',
          '480.50',
          null,
          '39,399.50',
        ),
        row(
          '06/11/26',
          'UPI-FRIEND-PAYMENT FROM PHONE',
          null,
          '1,000.00',
          '40,399.50',
        ),
      ]),
      // Footer, further left than any description.
      ...page(1, [
        [(20, 'HDFC'), (50, 'BANK'), (80, 'LIMITED')],
        [(20, 'STATEMENT'), (70, 'SUMMARY'), (120, ':-')],
      ], top: 200),
    ];

    test('reads every row and checks the running balance', () {
      final st = readPdfStatement(words);
      expect(st.lines, hasLength(5));
      expect(st.addsUp, isTrue);
      expect(st.balanceRowsChecked, 4);
      expect(st.opening, rupeesToPaise(10000));
      expect(st.closing, rupeesToPaise(40399.5));
      expect(
        [for (final l in st.lines) l.amount],
        [-12000, 5000000, -2000000, -48050, 100000],
      );
      expect(st.lines[2].narration, contains('PAYMENT'));
      expect(st.lines.last.narration, isNot(contains('HDFC')));
      expect(st.lines.first.reference, '0000123456789');
    });

    test('a row the balance doesn\'t agree with is reported', () {
      final broken = [
        for (final w in words)
          w.text == '480.50'
              ? PdfWord(w.page, w.x0, w.x1, w.top, w.bottom, '400.50')
              : w,
      ];
      final st = readPdfStatement(broken);
      expect(st.addsUp, isFalse);
      expect(st.brokenRows, [3]);
    });

    test('no headings: a clear error', () {
      expect(
        () => readPdfStatement(
          page(0, [
            [(30, 'Hello'), (90, 'world')],
          ]),
        ),
        throwsA(isA<StatementReadError>()),
      );
    });
  });

  group('Excel and CSV statements', () {
    test('debit and credit columns', () {
      final rows = parseCsv(
        'Account statement,,,,\n'
        'Txn Date,Description,Debit,Credit,Balance\n'
        '01-11-2026,"UPI-SHOP, MALL-SHOP@YBL-SHIRT",1500.00,,8500.00\n'
        ',continued text,,,\n'
        '02-11-2026,REFUND,,200.00,8700.00\n',
      );
      final st = readTableStatement(rows);
      expect(st.lines, hasLength(2));
      expect(st.addsUp, isTrue);
      expect(st.lines.first.narration, contains('continued text'));
      expect(st.lines.first.amount, -150000);
    });

    test('one amount column with Dr/Cr', () {
      final st = readTableStatement([
        ['Date', 'Particulars', 'Amount', 'Dr/Cr', 'Balance'],
        ['01/11/2026', 'ATM', '500.00', 'Dr', '1500.00'],
        ['02/11/2026', 'Interest', '10.00', 'Cr', '1510.00'],
      ]);
      expect([for (final l in st.lines) l.amount], [-50000, 1000]);
      expect(st.addsUp, isTrue);
    });

    test('a layout you set is used for that bank', () {
      final rows = [
        ['When', 'What', 'Out', 'In', 'Left'],
        ['01/11/2026', 'ATM', '500.00', '', '1500.00'],
      ];
      expect(
        () => readTableStatement(rows),
        throwsA(isA<StatementReadError>()),
      );
      final layout = StatementLayout(
        signature: layoutSignature(rows.first),
        roles: [
          ColumnRole.date,
          ColumnRole.description,
          ColumnRole.debit,
          ColumnRole.credit,
          ColumnRole.balance,
        ],
      );
      final st = readTableStatement(rows, layouts: {layout.signature: layout});
      expect(st.lines.single.amount, -50000);
    });

    test('xlsx files read back', () {
      final bytes = encodeXlsx({
        'Sheet1': [
          ['Date', 'Narration', 'Withdrawal', 'Deposit', 'Balance'],
          [DateTime.utc(2026, 11, 1), 'UPI-A-B-COFFEE', 120, null, 880],
        ],
      });
      final wb = XlsxWorkbook.decode(bytes);
      final rows = [
        for (final r in wb.sheets['Sheet1']!)
          [for (final c in r) c?.text ?? ''],
      ];
      final st = readTableStatement(rows);
      expect(st.lines.single.date, DateTime.utc(2026, 11, 1));
      expect(st.lines.single.amount, -12000);
    });
  });

  group('comparing with Nectar', () {
    NectarBook book() => NectarBook(
      startDate: day(1),
      accounts: [hdfcBank, hdfcCard, mayura, phonepe],
      parties: [sajan, cax],
      categories: [Category('Food and Dining'), Category('Groceries')],
      entities: ['Personal', 'CAX'],
      txns: [
        txn(
          TxnType.expense,
          120,
          hdfcBank,
          date: day(1),
          description: 'Coffee',
          category: 'Food and Dining',
        ),
        // Logged a day late: still the same payment.
        txn(
          TxnType.transfer,
          20000,
          hdfcBank,
          to: hdfcCard,
          date: day(4),
          description: 'Card bill',
        ),
        // On the statement as 480.50.
        txn(
          TxnType.expense,
          480,
          hdfcBank,
          date: day(5),
          description: 'Grocer veg',
          category: 'Groceries',
        ),
        // Never happened in the bank.
        txn(
          TxnType.expense,
          999,
          hdfcBank,
          date: day(6),
          description: 'Mystery',
        ),
        // Two wallet withdrawals logged as one.
        txn(
          TxnType.transfer,
          800,
          phonepe,
          to: hdfcBank,
          date: day(7),
          description: 'PhonePe to HDFC',
        ),
      ],
    );

    ReadStatement statement() => readTableStatement([
      ['Date', 'Narration', 'Withdrawal', 'Deposit', 'Balance'],
      [
        '01/11/2026',
        'UPI-CAFE ONE-CAFE@OKAXIS-COFFEE',
        '120.00',
        '',
        '9880.00',
      ],
      ['02/11/2026', 'SALARY ACME', '', '50000.00', '59880.00'],
      [
        '03/11/2026',
        'IMPS-1234-ME-HDFC RUPAY CC-BILL',
        '20000.00',
        '',
        '39880.00',
      ],
      ['05/11/2026', 'UPI-GROCER-GROCER@YBL-VEG', '480.50', '', '39399.50'],
      ['07/11/2026', 'UPI-PHONEPE-WD', '', '300.00', '39699.50'],
      ['07/11/2026', 'UPI-PHONEPE-WD', '', '500.00', '40199.50'],
    ]);

    test('matches, finds what\'s missing and extra, and explains the gap', () {
      final b = book();
      final r = reconcile(b, hdfcBank.id, statement());
      expect(r.of(FindingKind.matched), hasLength(2)); // coffee, bill
      // Two wallet withdrawals logged as one.
      expect(r.of(FindingKind.split).single.lines, hasLength(2));
      expect(
        r.of(FindingKind.amountDiffers).single.txn!.description,
        'Grocer veg',
      );
      expect(r.of(FindingKind.extra).single.txn!.description, 'Mystery');
      final missing = r.of(FindingKind.missing).single;
      expect(missing.line!.amount, rupeesToPaise(50000));
      expect(missing.suggestion!.type.isInflow, isTrue);
      expect(missing.suggestion!.accountId, hdfcBank.id);
      expect(r.gap, r.explained);
      expect(r.openingGap, 0);
    });

    test('a payment to your own card becomes a transfer', () {
      final b = book();
      final qe = b.quickEntry(clock: () => day(30));
      final d = suggestEntry(
        qe,
        b,
        hdfcBank,
        StatementLine(
          index: 0,
          date: day(9),
          narration: 'NEFT DR-IDFB0080158-ME-NETBANK, MUM-HDFCH0137-IDFCMAYURA',
          amount: -1160900,
        ),
      );
      expect(d.type, TxnType.transfer);
      expect(d.accountId, hdfcBank.id);
      expect(d.toAccountId, mayura.id);
    });

    test('rows before the book starts aren\'t compared', () {
      final b = book()..startDate = day(3);
      final r = reconcile(b, hdfcBank.id, statement());
      expect(r.skippedBeforeStart, 2);
    });

    Account bank(String id, String name) =>
        Account(id: id, name: name, kind: AccountKind.bank);
    StatementLine row(int i, DateTime d, String n, num rupees) => StatementLine(
      index: i,
      date: d,
      narration: n,
      amount: rupeesToPaise(rupees),
    );
    ReadStatement read(List<StatementLine> ls) =>
        ReadStatement(lines: ls, headers: const [], roles: const []);

    test('one entry paid as two rows, even with glued words', () {
      final b = NectarBook(
        startDate: day(1, 10),
        accounts: [hdfcBank],
        txns: [
          txn(
            TxnType.repaid,
            86042,
            hdfcBank,
            date: day(1, 10),
            description: 'Paid to Ctrl Alt Xp for repayment',
          ),
        ],
      );
      final r = reconcile(
        b,
        hdfcBank.id,
        read([
          row(
            0,
            day(1, 10),
            'FT-XX4571-REPAYMENTSREELEKHM-CONTROL ALT EXPERIENCE PVT LTD',
            -50000,
          ),
          row(
            1,
            day(1, 10),
            'UPI-XXXX4571-HDFC0000001-392377-REPAYMENT SREELEKS',
            -36042,
          ),
        ]),
      );
      expect(r.of(FindingKind.split).single.lines, hasLength(2));
      expect(r.of(FindingKind.missing), isEmpty);
      expect(r.of(FindingKind.amountDiffers), isEmpty);
    });

    test('a note like "paid as 50,000 and 36,042" settles a split', () {
      final b = NectarBook(
        startDate: day(1, 10),
        accounts: [hdfcBank],
        txns: [
          txn(
            TxnType.expense,
            86042,
            hdfcBank,
            date: day(1, 10),
            description: 'Settled up',
            notes: 'Paid as 50,000 and 36,042',
          ),
        ],
      );
      final r = reconcile(
        b,
        hdfcBank.id,
        read([
          row(0, day(1, 10), 'NEFT-ACME', -50000),
          row(1, day(2, 10), 'UPI-SOMEONE', -36042),
        ]),
      );
      expect(r.of(FindingKind.split), hasLength(1));
    });

    test('investments are compared as one total a month', () {
      final b = NectarBook(
        startDate: day(1, 10),
        accounts: [hdfcBank],
        txns: [
          txn(
            TxnType.expense,
            5000,
            hdfcBank,
            date: day(1, 10),
            description: 'SIP Investment',
            category: 'Investment and SIP',
          ),
        ],
      );
      final r = reconcile(
        b,
        hdfcBank.id,
        read([
          for (final (i, a) in [(0, 1500), (1, 1000), (2, 1500), (3, 1000)])
            row(
              i,
              day(1 + i, 10),
              'UPI-AUTOPAY-INDIAN CLEARING CORP-ICCLZR@ YESPAY',
              -a,
            ),
          row(
            4,
            day(9, 10),
            'FT- 31253-BILAL BIN-5750 BSE CLEARING LIMITED',
            100,
          ),
        ]),
      );
      final g = r.of(FindingKind.group).single;
      expect(g.label, 'Investments, Oct 2026');
      expect(g.bankOut, rupeesToPaise(-5000));
      expect(g.bankIn, rupeesToPaise(100));
      expect(g.nectarTotal, rupeesToPaise(-5000));
      expect(g.effect, rupeesToPaise(100));
      expect(r.of(FindingKind.missing), isEmpty);
      expect(r.explained, rupeesToPaise(100));
    });

    test('money to your own account: your name and the bank code', () {
      final au = bank('acc-au-bank', 'AU Bank');
      final b = NectarBook(
        startDate: day(1, 10),
        accounts: [hdfcBank, au],
        ownerNames: ['Bilal Bin Nazar'],
      );
      final qe = b.quickEntry(clock: () => day(30));
      Draft s(String n, num a) => suggestEntry(
        qe,
        b,
        hdfcBank,
        row(0, day(2, 10), n, a),
        ownerNames: b.ownerNames,
      );
      final own = s(
        'UPI-MRBILAL BIN NAZAR-9847505594-6@AXL-AUBL000FNCR-436458927329-PAYMENT FOR CAR IN',
        -1500,
      );
      expect(own.type, TxnType.transfer);
      expect(own.accountId, hdfcBank.id);
      expect(own.toAccountId, au.id);
      expect(own.description, startsWith('To AU Bank'));
      // Someone else paying you, with your name in the remark: not a transfer.
      final dad = s(
        'UPI-NAZARKUNJU M-****OR-1@OKICICI-KSBK0001252-669697425777-BILAL BIN NAZAR',
        100000,
      );
      expect(dad.type, isNot(TxnType.transfer));
      final cred = s(
        'UPI-CRED CLUB-****CLUB@AXISB-UTIB0000114-9380-PAYMENT ON CRED',
        -8174.28,
      );
      expect(cred.type, TxnType.transfer);
      expect(cred.description, 'Card bill via CRED');
    });

    test('already in Nectar on another account: says so', () {
      final b = NectarBook(
        startDate: day(1, 10),
        accounts: [hdfcBank, hdfcCard],
        txns: [
          txn(
            TxnType.expense,
            180,
            hdfcCard,
            date: day(21, 10),
            description: 'Ram Medicals near home',
          ),
        ],
      );
      final r = reconcile(
        b,
        hdfcBank.id,
        read([
          row(0, day(21, 10), 'UPI-RAM MEDICAL-***ZIQH@PTY-MEDICINE', -180),
        ]),
      );
      expect(
        r.of(FindingKind.missing).single.elsewhere!.accountId,
        hdfcCard.id,
      );
    });

    test('the holder and account number come from the letterhead', () {
      final h = readStatementHeader([
        'Page No .: 1',
        'MR BILAL BIN NAZAR',
        'KERALA INDIA Account No : 59101120081996 CAGEN',
      ]);
      expect(h.holder, 'BILAL BIN NAZAR');
      expect(h.accountNumber, '59101120081996');
    });
  });
}
