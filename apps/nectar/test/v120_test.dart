// 1.2: statement passwords remembered per account; tried before asking.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/platform/statement_file.dart';
import 'package:nectar/state/sheets_sync.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:nectar/platform/statement_passwords.dart';
import 'package:nectar/ui/pages/settings_page.dart';
import 'package:pdfrx/pdfrx.dart';

import 'helpers.dart';

// A made-up card statement locked with the password "asha0101".
final locked = File('test/fixtures/locked-card-statement.pdf')
    .readAsBytesSync();

void main() {
  setUp(() => StatementPasswords.memoryForTests = {});
  tearDown(() => StatementPasswords.memoryForTests = null);

  group('opening a locked statement', () {
    setUpAll(() async {
      await pdfrxInitialize(
        tmpPath: Directory.systemTemp.createTempSync('pdfium').path,
      );
      statementPdfIsReady();
    });

    test('a typed password opens it and can be remembered', () async {
      final asked = <bool>[];
      final o = await openWithSavedPasswords(
        'card.pdf',
        locked,
        ask: (retry) async {
          asked.add(retry);
          return asked.length == 1 ? ('wrong', true) : ('asha0101', true);
        },
      );
      expect(asked, [false, true], reason: 'asked again after a wrong one');
      expect(o.typed, 'asha0101');
      expect(o.remember, isTrue);
      expect(o.passwordOf, isNull);
      final st = readStatement(o.source, const {});
      expect(st.isCard, isTrue);
      expect(st.last4, '4321');
      expect(st.totalOut, 170050);
    });

    test('saved passwords are tried first, without asking', () async {
      await StatementPasswords.instance.save('acc-a', 'nope1234');
      await StatementPasswords.instance.save('acc-b', 'asha0101');
      final o = await openWithSavedPasswords(
        'card.pdf',
        locked,
        ask: (_) async => fail('should not ask'),
      );
      expect(o.passwordOf, 'acc-b');
      expect(o.typed, isNull);
    });

    test('with none that works and no one to ask, it stays locked', () async {
      await StatementPasswords.instance.save('acc-a', 'nope1234');
      expect(
        () => openWithSavedPasswords('card.pdf', locked),
        throwsA(isA<WrongPassword>()),
      );
    });

    test('a PDF with no password never touches them', () async {
      await StatementPasswords.instance.save('acc-a', 'nope1234');
      final o = await openWithSavedPasswords(
        'card.pdf',
        File('test/fixtures/card-statement.pdf').readAsBytesSync(),
        ask: (_) async => fail('should not ask'),
      );
      expect(o.passwordOf, isNull);
      expect(o.typed, isNull);
    });
  });

  testWidgets('Settings lists saved passwords by account and forgets them', (
    tester,
  ) async {
    StatementPasswords.memoryForTests = {
      'acc-sbi-octane-cc': 'secret',
      'gone-account': 'old',
    };
    final (state, _) = await startApp(tester, book: sampleBook());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              return TextButton(
                onPressed: () => showStatementPasswords(c, state),
                child: const Text('open'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('SBI Octane CC'), findsOneWidget);
    expect(find.text('An account removed since'), findsOneWidget);
    expect(find.text('secret'), findsNothing, reason: 'never shown');
    await tester.tap(find.byKey(const Key('forgetPassword-acc-sbi-octane-cc')));
    await tester.pumpAndSettle();
    expect(find.text('SBI Octane CC'), findsNothing);
    expect(StatementPasswords.memoryForTests, {'gone-account': 'old'});
  });

  testWidgets('Plan tab: limits and recurring payments sync both ways', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setCategoryLimit('Fuel', rupeesToPaise(5000));
    final book = state.book!;
    final log = LogAdapter(book);
    final rec = RecurringAdapter(book);
    final limits = LimitsAdapter(book);
    final logRows = <List<Object?>>[
      log.inputs,
      for (final t in book.txns)
        [for (final h in log.inputs) toCell(log.toCells(t)[h])],
    ];
    final limited = book.categories.where((c) => c.monthlyLimit != null);
    final n = [
      limited.length,
      book.recurring.length,
    ].reduce((a, b) => a > b ? a : b);
    final planRows = <List<Object?>>[
      [
        'Monthly Limit',
        toCell(book.monthlyLimit == null ? null : book.monthlyLimit! / 100),
      ],
      [],
      ['Category', 'Limit', null, ...rec.inputs],
      for (var i = 0; i < n; i++)
        [
          if (i < limited.length) ...[
            limited.elementAt(i).name,
            limited.elementAt(i).monthlyLimit! / 100,
          ] else ...[
            null,
            null,
          ],
          null,
          if (i < book.recurring.length)
            for (final h in rec.inputs)
              toCell(rec.toCells(book.recurring[i])[h]),
        ],
    ];
    final mem = MemorySheets({
      'Log': TabSnapshot('Log', logRows),
      'Plan': TabSnapshot('Plan', planRows),
    });
    state.sheets = SheetsSync(state, service: (_, _) => mem);
    await state.sheets.setKey(
      '{"type":"service_account","client_email":"n@demo.iam.gserviceaccount.com"}',
    );
    await state.sheets.link(
      SheetBook.personal,
      'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit',
    );
    await state.sheets.syncNow();
    expect(state.sheets.error, isNull);
    expect(state.sheets.incoming, isEmpty);
    expect(limits.records(), isNotEmpty, reason: 'the sample has limits');

    // In the sheet: a new monthly limit and a higher limit for a category.
    final g = mem.grids['Plan']!;
    g[0][1] = 75000;
    final cat = g[3][0] as String;
    g[3][1] = (g[3][1] as num) + 500;
    await state.sheets.syncNow();
    expect(state.sheets.incoming, hasLength(2));
    await state.sheets.approveAllClean();
    final b = state.book!;
    expect(b.monthlyLimit, rupeesToPaise(75000));
    final c = b.categories.firstWhere((x) => x.name == cat);
    expect(c.monthlyLimit, rupeesToPaise((g[3][1] as num).toDouble()));

    // Approving starts a sync of its own: let it finish.
    for (var i = 0; i < 100 && state.sheets.running; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }

    // In Nectar: a recurring payment goes; its cells in the sheet clear.
    final gone = b.recurring.first;
    await state.deleteRecurring(gone.id);
    await state.sheets.syncNow();
    expect(state.sheets.incoming, isEmpty);
    expect(g[3][0], cat, reason: 'the limit beside it stays');
    expect([
      for (final r in g) r.length > 3 ? r[3] : null,
    ], isNot(contains(gone.name)));
  });

  testWidgets('Log tab: a Bill column links to the bill in Drive', (
    tester,
  ) async {
    final book0 = sampleBook();
    final t = book0.txns.first;
    book0.attachments.addAll([
      Attachment(
        id: 'f1',
        owner: 'txn:${t.id}',
        name: 'bill.jpg',
        size: 10,
        sha256: 'x',
        added: DateTime.utc(2026, 11),
        drivePath: 'Personal/2026-11/bill.jpg',
      ),
      Attachment(
        id: 'f2',
        owner: 'txn:${t.id}',
        name: 'second.pdf',
        size: 10,
        sha256: 'y',
        added: DateTime.utc(2026, 11),
      ),
    ]);
    final (state, _) = await startApp(tester, book: book0);
    final book = state.book!;
    final log = LogAdapter(book);
    final mem = MemorySheets({
      'Log': TabSnapshot('Log', [
        log.inputs,
        for (final x in book.txns)
          [for (final h in log.inputs) toCell(log.toCells(x)[h])],
      ]),
    });
    final asked = <String>[];
    state.sheets = SheetsSync(
      state,
      service: (_, _) => mem,
      findLink: (path) async {
        asked.add(path);
        return 'https://drive.google.com/file/d/abc/view';
      },
    );
    await state.sheets.setKey(
      '{"type":"service_account","client_email":"n@demo.iam.gserviceaccount.com"}',
    );
    await state.sheets.link(
      SheetBook.personal,
      'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit',
    );
    await state.sheets.syncNow();
    expect(state.sheets.error, isNull);
    expect(asked, ['Personal/2026-11/bill.jpg'], reason: 'only bills in Drive');
    final g = mem.grids['Log']!;
    final bill = g[0].indexOf('Bill');
    expect(bill, greaterThan(log.inputs.length));
    final row = g.indexWhere((r) => r.contains(t.id));
    expect(
      g[row][bill],
      '=HYPERLINK("https://drive.google.com/file/d/abc/view","bill.jpg +1 more")',
    );
    expect(state.sheets.incoming, isEmpty);

    // Looked up once: the next sync doesn't ask Drive again.
    await state.sheets.syncNow();
    expect(asked, hasLength(1));
  });
}
