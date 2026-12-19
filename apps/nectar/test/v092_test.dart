// 0.9.2: what you typed survives leaving the app and the lock; loan
// payoffs are left out of monthly spend.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/ui/pages/regular_page.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

Txn payoff() => Txn(
  id: 'payoff',
  date: DateTime.utc(2026, 11, 10),
  type: TxnType.repaid,
  amount: rupeesToPaise(150000),
  accountId: 'acc-hdfc-bank',
  description: 'CSOL loan paid off',
  category: 'EMI and Loan',
  entity: 'Personal',
  partyId: 'party-sajan',
);

void main() {
  testWidgets('phone: half-typed text is still there after leaving', (
    tester,
  ) async {
    final (state, _) = await startApp(
      tester,
      book: sampleBook(),
      size: const Size(390, 844),
    );
    await state.setPref('lock', true);
    await state.setPref('lockAfter', 60);
    state.unlock();
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('phoneQuickAdd')),
      'half typed',
    );
    await tester.pump();

    // Into the app switcher: covered, nothing of the app shows.
    state.left(cover: true);
    await tester.pump();
    expect(find.text('half typed'), findsNothing);
    state.resumed();
    await tester.pump();
    expect(find.text('half typed'), findsOneWidget);

    // Locked and unlocked: still there.
    state.lockNow(byHand: true);
    await tester.pump();
    expect(find.text('Nectar is locked'), findsOneWidget);
    expect(find.text('half typed'), findsNothing);
    state.unlock();
    await tester.pump();
    expect(find.text('half typed'), findsOneWidget);
  });

  testWidgets('Mac: an open form stays open under the lock', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', true);
    state.unlock();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add entry').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'not lost');
    await tester.pump();
    state.lockNow(byHand: true);
    await tester.pumpAndSettle();
    expect(find.text('Nectar is locked'), findsOneWidget);
    expect(find.text('not lost'), findsNothing);
    state.unlock();
    await tester.pumpAndSettle();
    expect(find.text('not lost'), findsOneWidget);
  });

  testWidgets('a loan payoff is left out of monthly spend, and can be put in', (
    tester,
  ) async {
    final b = sampleBook()..txns.add(payoff());
    final (state, store) = await startApp(tester, book: b);
    await state.setPref('lock', false);
    state.unlock();
    await tester.pumpAndSettle();
    final line = find.byKey(const Key('leftOutLine'));
    await tester.ensureVisible(line);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('₹1,50,000 left out: loan payoffs'),
      findsOneWidget,
    );
    final out = totalOut(store.book!, 2026, 11);
    expect(out.leftOut, rupeesToPaise(150000));

    // Shown in the chart when asked.
    await tester.ensureVisible(find.byKey(const Key('spendOneOffs')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('spendOneOffs')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Includes ₹1,50,000'), findsOneWidget);

    // The entry's own switch puts it into monthly spend.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SpendSwitch(state: state, txn: store.book!.txns.last),
        ),
      ),
    );
    expect(find.text('Left out of monthly spend'), findsOneWidget);
    await tester.tap(find.byKey(const Key('countInSpend')));
    await tester.pump();
    expect(store.book!.spendOverrides['payoff'], isTrue);
    expect(totalOut(store.book!, 2026, 11).leftOut, 0);
  });

  testWidgets('a new entry keeps only a switch that differs from Nectar', (
    tester,
  ) async {
    final (state, store) = await startApp(tester, book: sampleBook());
    Draft draft(TxnType type, num amount, String? category) =>
        Draft(text: 'x', date: DateTime.utc(2026, 11, 12))
          ..type = type
          ..amount = rupeesToPaise(amount)
          ..accountId = 'acc-hdfc-bank'
          ..category = category
          ..entity = 'Personal'
          ..partyId = 'party-sajan'
          ..description = 'x';
    expect(
      await state.saveDraft(
        draft(TxnType.repaid, 150000, 'EMI and Loan')..inSpend = true,
      ),
      isEmpty,
    );
    final loan = store.book!.txns.last;
    expect(store.book!.spendOverrides[loan.id], isTrue);
    await state.saveDraft(
      draft(TxnType.expense, 300, 'Food and Dining')..inSpend = true,
    );
    expect(store.book!.spendOverrides[store.book!.txns.last.id], isNull);
  });
}
