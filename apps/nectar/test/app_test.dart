import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

void main() {
  testWidgets('first run offers import or an empty start', (tester) async {
    final (state, store) = await startApp(tester);
    expect(find.text('Welcome to Nectar'), findsOneWidget);
    expect(find.byKey(const Key('importSheet')), findsOneWidget);

    await tester.tap(find.text('Start empty'));
    await tester.pumpAndSettle();
    expect(state.book, isNotNull);
    expect(store.saves, 1);
    // Everything is recorded for sync from the start.
    expect(store.sync!.outbox, isNotEmpty);
    expect(find.text('November 2026'), findsOneWidget);
  });

  testWidgets('home shows totals, due soon and the review banner', (
    tester,
  ) async {
    await startApp(tester, book: sampleBook());
    // 50,000 - 4,000 top-up - 2,000 lent + 4,000 into PhonePe
    expect(find.text('₹48,000'), findsOneWidget);
    expect(find.textContaining('1 entry needs a look'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Due in the next 10 days'),
      300,
      scrollable: find
          .ancestor(of: find.text('₹48,000'), matching: find.byType(Scrollable))
          .first,
    );
    expect(find.text('Due in the next 10 days'), findsOneWidget);
    expect(find.text('HDFC RuPay CC'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick add reads the sentence and saves after confirm', (
    tester,
  ) async {
    final (state, store) = await startApp(tester, book: sampleBook());
    await tester.enterText(
      find.byKey(const Key('quickAdd')),
      'chai 40 on octane',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    // Understood in full: one line to check.
    expect(find.text('“chai 40 on octane”'), findsOneWidget);
    expect(find.text('₹40'), findsOneWidget);
    expect(find.byKey(const Key('part-category')), findsOneWidget);
    await tester.tap(find.byKey(const Key('moreDetails')));
    await tester.pumpAndSettle();
    expect(find.text('New entry'), findsOneWidget);
    final amount = tester.widget<TextField>(find.byKey(const Key('amount')));
    expect(amount.controller!.text, '40');
    expect(find.text('SBI Octane CC'), findsWidgets);

    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    expect(find.text('New entry'), findsNothing);
    final saved = store.book!.txns.last;
    expect(saved.amount, rupeesToPaise(40));
    expect(saved.accountId, 'acc-sbi-octane-cc');
    expect(saved.category, 'Food and Dining');
    expect(state.book!.txns, hasLength(7));
  });

  testWidgets('an incomplete entry is not saved and says why', (tester) async {
    final (_, store) = await startApp(tester, book: sampleBook());
    final savesBefore = store.saves;
    await tester.enterText(
      find.byKey(const Key('quickAdd')),
      'lent to someone',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    expect(find.text('Add an amount'), findsOneWidget);
    expect(find.text('Lent needs a person or party'), findsOneWidget);
    expect(store.saves, savesBefore);
  });

  testWidgets('ledger: open an entry, change the amount, save', (tester) async {
    final (state, store) = await startApp(tester, book: sampleBook());
    await tester.tap(find.byKey(const Key('nav-ledger')));
    await tester.pumpAndSettle();
    expect(find.textContaining('6 entries'), findsOneWidget);

    await tester.tap(find.text('Petrol i20'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('editEntry')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('editEntry')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '2300+100');
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();

    final t = store.book!.txns.firstWhere((x) => x.description == 'Petrol i20');
    expect(t.amount, rupeesToPaise(2400));
    expect(state.book!.txns, hasLength(6));
  });

  testWidgets('ledger search narrows the list', (tester) async {
    await startApp(tester, book: sampleBook());
    await tester.tap(find.byKey(const Key('nav-ledger')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search')), 'gemini');
    await tester.pumpAndSettle();
    expect(find.textContaining('1 entries'), findsOneWidget);
    expect(find.text('Google Gemini'), findsOneWidget);
  });

  testWidgets('needs review: fixing a row imports it', (tester) async {
    final (state, store) = await startApp(tester, book: sampleBook());
    await tester.tap(find.byKey(const Key('nav-review')));
    await tester.pumpAndSettle();
    expect(find.text('A transfer needs a "to" account'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fix-review-1')));
    await tester.pumpAndSettle();
    expect(find.text('Fix Log!42'), findsOneWidget);

    await tester.tap(find.byKey(const Key('toAccount')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PhonePe Wallet').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();

    expect(store.book!.review, isEmpty);
    final t = store.book!.txns.last;
    expect(t.toAccountId, 'acc-phonepe-wallet');
    expect(t.sheetRef, 'Log!42');
    expect(find.text('All clear. Nothing waiting.'), findsOneWidget);
    expect(state.book!.review, isEmpty);
  });

  testWidgets('cards: a statement total is checked against entries', (
    tester,
  ) async {
    final (_, store) = await startApp(tester, book: sampleBook());
    await tester.tap(find.byKey(const Key('nav-cards')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addStatement')));
    await tester.pumpAndSettle();
    // HDFC RuPay: opening 5,000 owed, nothing else before 13 Nov.
    await tester.enterText(find.byKey(const Key('statementTotal')), '5019.55');
    await tester.pumpAndSettle();
    expect(find.textContaining('₹19.55 on the statement'), findsOneWidget);
    await tester.tap(find.text('Save statement'));
    await tester.pumpAndSettle();
    expect(store.book!.statements.single.total, 501955);
    expect(find.textContaining('₹19.55 on the statement'), findsOneWidget);
  });

  testWidgets('every page draws without layout errors', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    for (final p in Section.values) {
      state.go(p);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'page ${p.name}');
    }
  });

  testWidgets('a narrow window still lays out', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    tester.view.physicalSize = const Size(980, 640);
    for (final p in Section.values) {
      state.go(p);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'page ${p.name}');
    }
  });

  testWidgets('⌘K jumps to quick add', (tester) async {
    await startApp(tester, book: sampleBook());
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byKey(const Key('quickAdd')));
    expect(field.focusNode!.hasFocus, isTrue);
  });
}
