// 1.1: share into Nectar (text, bills, statements); bills read on the
// device; card statements matched to their card.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/platform/bill_text.dart';
import 'package:nectar/platform/share_in.dart';
import 'package:nectar/platform/statement_file.dart';
import 'package:nectar/platform/statement_passwords.dart';
import 'package:nectar/ui/entry_editor.dart';
import 'package:nectar/ui/pages/statement_page.dart';
import 'package:nectar/ui/shared_in.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

/// Lets real file reads and writes finish between frames.
Future<void> settle(WidgetTester tester, [int rounds = 6]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
  }
}

BuildContext appContext(WidgetTester tester) =>
    tester.element(find.byType(Scaffold).first);

/// A made-up card statement: rows with DR/CR, and the totals printed.
List<PdfWord> cardWords(String last4) {
  List<PdfWord> line(double y, List<(double, String)> cells) => [
    for (final (x, t) in cells) PdfWord(0, x, x + t.length * 4.5, y, y + 6, t),
  ];
  (double, String) money(String s) => (520 - s.length * 4.5, s);
  return [
    ...line(40, [(40, 'Card'), (70, 'XXXX$last4')]),
    ...line(60, [(40, 'Purchases'), money('1,700.50')]),
    ...line(75, [(40, 'Payments'), money('5,000.00')]),
    ...line(140, [
      (40, '02/11/2026'),
      (100, 'GROCER'),
      money('1,200.50'),
      (525, 'DR'),
    ]),
    ...line(157, [
      (40, '05/11/2026'),
      (100, 'PAYMENT'),
      (145, 'RECEIVED'),
      money('5,000.00'),
      (525, 'CR'),
    ]),
    ...line(174, [
      (40, '09/11/2026'),
      (100, 'CAFE'),
      money('500.00'),
      (525, 'DR'),
    ]),
  ];
}

void main() {
  tearDown(() => billLinesForTests = null);

  testWidgets('shared text (a bank SMS) opens a new entry read from it', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    openShared(
      appContext(tester),
      state,
      SharedBatch(text: '450 petrol on Octane'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(EntryEditor), findsOneWidget);
    expect(find.textContaining('450'), findsWidgets);
  });

  testWidgets('a shared bill photo is attached and read into the entry', (
    tester,
  ) async {
    billLinesForTests = (name, bytes) async => [
      'TAX INVOICE',
      'GREEN LEAF RESTAURANT',
      'Date: 24/11/2026',
      'Sub Total 260.00',
      'Grand Total ₹ 273.00',
    ];
    final tmp = Directory.systemTemp.createTempSync('nectar-share');
    final (state, store) = await startApp(
      tester,
      book: sampleBook(),
      filesDir: tmp,
    );
    await state.setPref('lock', false);
    final count = store.book!.txns.length;
    openShared(
      appContext(tester),
      state,
      SharedBatch(
        files: [
          SharedFile('bill.jpg', Uint8List.fromList([1, 2, 3])),
        ],
      ),
    );
    String? note() => find.byKey(const Key('billNote')).evaluate().isEmpty
        ? null
        : tester.widget<Text>(find.byKey(const Key('billNote'))).data;
    for (
      var i = 0;
      i < 100 && (note() ?? 'Reading').startsWith('Reading');
      i++
    ) {
      await settle(tester, 1);
    }
    expect(find.byType(EntryEditor), findsOneWidget);
    expect(
      find.textContaining('Read the amount, date and shop'),
      findsOneWidget,
    );
    expect(find.text('273'), findsOneWidget);
    expect(find.text('Green Leaf Restaurant'), findsOneWidget);
    expect(find.text('Check this'), findsWidgets);

    // Pick the card and save: the bill stays on the new entry.
    await tester.ensureVisible(find.byKey(const Key('account')));
    await tester.tap(find.byKey(const Key('account')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SBI Octane CC').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save')));
    await settle(tester);
    final b = store.book!;
    expect(b.txns.length, count + 1);
    final t = b.txns.last;
    expect(t.amount, 27300);
    expect(t.date, DateTime.utc(2026, 11, 24));
    expect(b.filesFor('txn:${t.id}'), hasLength(1));
  });

  testWidgets('a bill closed without saving leaves nothing behind', (
    tester,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('nectar-share2');
    final (state, store) = await startApp(
      tester,
      book: sampleBook(),
      filesDir: tmp,
    );
    await state.setPref('lock', false);
    openShared(
      appContext(tester),
      state,
      SharedBatch(
        files: [
          SharedFile('bill.jpg', Uint8List.fromList([1, 2, 3])),
        ],
      ),
    );
    await settle(tester);
    expect(store.book!.attachments, hasLength(1));
    await tester.tapAt(const Offset(5, 5)); // outside the dialog
    await settle(tester);
    expect(find.byType(EntryEditor), findsNothing);
    expect(store.book!.attachments, isEmpty);
  });

  testWidgets('a card statement opens on the card with those last 4 digits', (
    tester,
  ) async {
    final book = sampleBook();
    final i = book.accounts.indexWhere((a) => a.id == 'acc-sbi-octane-cc');
    book.accounts[i] = book.accounts[i].copyWith(last4: '4321');
    final (state, _) = await startApp(tester, book: book);
    await state.setPref('lock', false);
    checkStatementFile(
      appContext(tester),
      state,
      null,
      'card.pdf',
      Uint8List(0),
      opened: OpenedStatement(PdfSource(cardWords('4321'))),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('statementAccount')), findsNothing);
    expect(find.byType(StatementPage), findsOneWidget);
    expect(find.text('SBI Octane CC statement'), findsOneWidget);
    expect(
      find.textContaining('the same totals the statement shows'),
      findsOneWidget,
    );
    expect(find.text('Spent, by the statement'), findsOneWidget);
  });

  testWidgets('an unknown card: you pick it, cards listed first', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    checkStatementFile(
      appContext(tester),
      state,
      null,
      'card.pdf',
      Uint8List(0),
      opened: OpenedStatement(PdfSource(cardWords('9999'))),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('statementAccount')), findsOneWidget);
    expect(find.text('Which account ends in 9999?'), findsOneWidget);
    final first = tester
        .widgetList<SimpleDialogOption>(find.byType(SimpleDialogOption))
        .first;
    expect((first.key as ValueKey<String>).value, contains('-cc'));
    await tester.tap(find.byKey(const Key('statementFor-acc-hdfc-rupay-cc')));
    await tester.pumpAndSettle();
    expect(find.text('HDFC RuPay CC statement'), findsOneWidget);
  });

  test('shared things wait until Nectar is ready', () {
    final got = <SharedBatch>[];
    ShareIn.instance.onArrived = () {
      final b = ShareIn.instance.take();
      if (b != null) got.add(b);
    };
    ShareIn.instance.add(SharedBatch(text: '  '));
    expect(got, isEmpty, reason: 'nothing in it');
    ShareIn.instance.add(SharedBatch(text: '120 tea'));
    expect(got.single.text, '120 tea');
    ShareIn.instance.onArrived = null;
  });

  testWidgets('statements saved from Gmail into Drive show on Home', (
    tester,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('nectar-gmail');
    final drive = Directory('${tmp.path}/drive')..createSync();
    final (state, _) = await startApp(
      tester,
      book: sampleBook(),
      filesDir: Directory('${tmp.path}/files')..createSync(),
    );
    await state.setPref('lock', false);
    await tester.runAsync(() async {
      await state.files.setDriveFolder(drive.path);
      final dir = Directory('${drive.path}/Nectar/Statements')
        ..createSync(recursive: true);
      File('${dir.path}/2026-12-12 IDFC card.pdf').writeAsBytesSync([1]);
      File('${dir.path}/notes.txt').writeAsStringSync('not a statement');
      await state.lookForStatements();
    });
    await tester.pumpAndSettle();
    expect(state.newStatements, hasLength(1));
    expect(find.byKey(const Key('newStatements')), findsOneWidget);
    expect(find.text('A new statement came in from Gmail.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('checkNewStatements')));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-12 IDFC card.pdf'), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('skipStatement-2026-12-12 IDFC card.pdf')),
    );
    await settle(tester);
    expect(find.text('All looked at.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('newStatements')), findsNothing);
    // Still looked at next time: the file stays in Drive.
    await tester.runAsync(state.lookForStatements);
    expect(state.newStatements, isEmpty);
  });

  testWidgets('the card whose saved password opened it is picked', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    checkStatementFile(
      appContext(tester),
      state,
      null,
      'card.pdf',
      Uint8List(0),
      opened: OpenedStatement(
        PdfSource(cardWords('9999')),
        passwordOf: 'acc-hdfc-rupay-cc',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('statementAccount')), findsNothing);
    expect(find.text('HDFC RuPay CC statement'), findsOneWidget);
  });

  testWidgets('a typed password with Remember is saved for the card you pick', (
    tester,
  ) async {
    StatementPasswords.memoryForTests = {};
    addTearDown(() => StatementPasswords.memoryForTests = null);
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    checkStatementFile(
      appContext(tester),
      state,
      null,
      'card.pdf',
      Uint8List(0),
      opened: OpenedStatement(
        PdfSource(cardWords('9999')),
        typed: 'asha0101',
        remember: true,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('statementFor-acc-sbi-octane-cc')));
    await tester.pumpAndSettle();
    expect(find.text('SBI Octane CC statement'), findsOneWidget);
    expect(StatementPasswords.memoryForTests, {
      'acc-sbi-octane-cc': 'asha0101',
    });
  });
}
