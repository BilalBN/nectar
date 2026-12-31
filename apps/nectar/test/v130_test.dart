// 1.3: claims by company tabs with stages inside; settled by month with
// filters; an amount to claim that isn't the whole bill.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/entry_editor.dart';
import 'package:nectar/ui/format.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

Txn claim(
  String id,
  String desc,
  num rupees,
  DateTime date,
  Claim stage, {
  String entity = 'CAX',
  Paise? claimAmount,
}) => Txn(
  id: id,
  date: date,
  type: TxnType.expense,
  amount: rupeesToPaise(rupees),
  accountId: 'acc-hdfc-bank',
  description: desc,
  category: 'Travel',
  entity: entity,
  claim: stage,
  claimAmount: claimAmount,
);

void main() {
  testWidgets('a tab per company; stages inside; the amount to claim shown', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final b = sampleBook();
    b.txns.add(
      claim(
        'cab',
        'Airport cab',
        1000,
        d(20),
        Claim.toClaim,
        claimAmount: rupeesToPaise(800),
      ),
    );
    final (state, _) = await startApp(tester, book: b);
    state.go(Section.claims);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('company-CAX')), findsOneWidget);
    expect(find.byKey(const Key('company-C4B')), findsOneWidget);
    await tester.tap(find.byKey(const Key('company-CAX')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('claimStages')), findsOneWidget);
    expect(find.text(formatInr(rupeesToPaise(800))), findsOneWidget);
    expect(
      find.textContaining('bill ${formatInr(rupeesToPaise(1000))}'),
      findsOneWidget,
    );

    // Moving it to Claimed: it leaves the To claim list.
    await tester.tap(find.byKey(const Key('claim-cab')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark 1 claimed'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('claim-cab')), findsNothing);
    await tester.tap(find.textContaining('Claimed ('));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('claim-cab')), findsOneWidget);
    expect(find.text('Mark settled'), findsOneWidget);
  });

  testWidgets('settled: by month, last 3 months first, older and search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final b = sampleBook();
    // Settled claims from June to November.
    for (var m = 6; m <= 11; m++) {
      b.txns
        ..add(claim('s$m-a', 'Hotel $m', 2000, d(5, m), Claim.received))
        ..add(claim('s$m-b', 'Taxi $m', 300, d(9, m), Claim.received));
    }
    b.txns.add(
      claim('s8-c', 'Projector rental', 4500, d(12, 8), Claim.received),
    );
    final (state, _) = await startApp(tester, book: b);
    state.go(Section.claims);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('company-CAX')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Settled ('));
    await tester.pumpAndSettle();

    // Last 3 months: September to November, newest open, others folded.
    expect(find.byKey(const Key('settledMonth-2026-11')), findsOneWidget);
    final list = find
        .descendant(
          of: find.byKey(const Key('claimsList')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const Key('settledMonth-2026-09')),
      200,
      scrollable: list,
    );
    expect(find.byKey(const Key('settledMonth-2026-08')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('settledMonth-2026-11')),
      -200,
      scrollable: list,
    );
    expect(find.text('Hotel 11'), findsOneWidget);
    expect(find.text('Hotel 10'), findsNothing, reason: 'October is folded');
    await tester.ensureVisible(find.byKey(const Key('settledMonth-2026-10')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settledMonth-2026-10')));
    await tester.pumpAndSettle();
    expect(find.text('Hotel 10'), findsOneWidget);

    // Older ones on request.
    await tester.scrollUntilVisible(
      find.byKey(const Key('settledOlder')),
      300,
      scrollable: list,
    );
    await tester.tap(find.byKey(const Key('settledOlder')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settledMonth-2026-06')),
      300,
      scrollable: list,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('settledSearch')),
      -300,
      scrollable: list,
    );

    // Search across all of them.
    await tester.enterText(find.byKey(const Key('settledSearch')), 'projector');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settledMonth-2026-08')), findsOneWidget);
    expect(find.byKey(const Key('settledMonth-2026-11')), findsNothing);
    expect(find.text('Projector rental'), findsOneWidget);
    expect(
      find.text('1 settled · ${money(rupeesToPaise(4500))}'),
      findsOneWidget,
    );
  });

  testWidgets('the entry form: amount to claim, saved only when different', (
    tester,
  ) async {
    final (state, store) = await startApp(tester, book: sampleBook());
    final draft = Draft(text: '', date: state.today)
      ..amount = rupeesToPaise(1000)
      ..accountId = 'acc-hdfc-bank'
      ..description = 'Team lunch'
      ..category = 'Food and Dining'
      ..entity = 'CAX'
      ..claim = Claim.toClaim;
    EntryEditor.show(
      tester.element(find.byType(Scaffold).first),
      state: state,
      draft: draft,
      onSave: state.saveDraft,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('claimAmount')), findsOneWidget);
    expect(find.text('The whole bill: 1000'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('claimAmount')), '750');
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    final t = store.book!.txns.firstWhere((x) => x.description == 'Team lunch');
    expect(t.amount, rupeesToPaise(1000));
    expect(t.claimAmount, rupeesToPaise(750));
    expect(t.unclaimed, rupeesToPaise(250));
    // Personal spend this month includes the ₹250 not claimed.
    final before = sampleBook().ledger.month(2026, 11).personalSpend;
    expect(
      store.book!.ledger.month(2026, 11).personalSpend,
      before + rupeesToPaise(250),
    );
  });
}
