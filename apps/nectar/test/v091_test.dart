// 0.9.1: regular payments, total out with investments, the problem log.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/platform/problem_log.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/pages/settings_page.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

NectarBook withSips() {
  final b = sampleBook();
  b.categories.add(Category('Investment and SIP'));
  for (final (n, day) in [('3rd', 15), ('4th', 19)]) {
    b.recurring.add(
      Recurring(
        id: 'sip-$n',
        name: 'SIP Contribution - $n Set',
        matchWords: ['SIP $n'],
        amount: rupeesToPaise(2000),
        dayOfMonth: day,
        accountId: 'acc-hdfc-bank',
        type: TxnType.expense,
        category: 'Investment and SIP',
        entity: 'Personal',
      ),
    );
  }
  return b;
}

Txn sip(int day) => Txn(
  id: 'sip-entry-$day',
  date: DateTime.utc(2026, 11, day),
  type: TxnType.expense,
  amount: rupeesToPaise(2000),
  accountId: 'acc-hdfc-bank',
  description: 'SIP',
  category: 'Investment and SIP',
  entity: 'Personal',
);

void main() {
  testWidgets('Regular payments: what is paid and due, no keywords needed', (
    tester,
  ) async {
    final b = withSips()..txns.add(sip(20));
    final (state, store) = await startApp(tester, book: b);
    await state.setPref('lock', false);
    state.unlock();
    state.go(Section.regular);
    await tester.pumpAndSettle();
    expect(find.text('Regular payments'), findsWidgets);
    // A plain "SIP" on the 20th pays the 4th set (due the 19th).
    expect(find.text('Paid 20 Nov'), findsOneWidget);
    expect(find.textContaining('Overdue since'), findsWidgets);

    // Add one.
    await tester.tap(find.byKey(const Key('addRegular')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('regularName')), 'Netflix');
    await tester.enterText(find.byKey(const Key('regularAmount')), '649');
    await tester.tap(find.byKey(const Key('saveRegular')));
    await tester.pumpAndSettle();
    expect(store.book!.recurring.any((r) => r.name == 'Netflix'), isTrue);
    expect(find.text('Netflix'), findsOneWidget);

    // The entry says what it counts as, and can be changed.
    state.go(Section.ledger);
    state.selectedTxnId = 'sip-entry-20';
    await tester.pumpAndSettle();
    expect(find.text('Counts as SIP Contribution - 4th Set'), findsOneWidget);
    await tester.tap(find.byKey(const Key('changeRegular')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not a regular payment').last);
    await tester.pumpAndSettle();
    expect(store.book!.recurringLinks['sip-entry-20'], '');
    expect(find.text('Not a regular payment'), findsOneWidget);
  });

  testWidgets('a new SIP entry shows which set it pays before saving', (
    tester,
  ) async {
    final (state, store) = await startApp(tester, book: withSips());
    await state.setPref('lock', false);
    state.unlock();
    await tester.enterText(
      find.byKey(const Key('quickAdd')),
      'SIP 2000 investment and sip from hdfc',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('countsAs')), findsOneWidget);
    expect(find.textContaining('Counts as SIP Contribution'), findsOneWidget);
  });

  testWidgets('Home shows total out, investments included, against the limit', (
    tester,
  ) async {
    final b = withSips()..txns.add(sip(20));
    final (state, _) = await startApp(tester, book: b);
    await state.setPref('lock', false);
    state.unlock();
    await tester.pumpAndSettle();
    expect(find.text('Total out this month'), findsOneWidget);
    final out = totalOut(state.book!, 2026, 11);
    expect(out.invested, rupeesToPaise(2000));
    // The spending panel: an Investments slice and the split.
    final line = find.byKey(const Key('totalOut'));
    await tester.ensureVisible(line);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('spent + ${moneyExactForTest(2000)} invested'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('spendInvestments')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('spendInvestments')));
    await tester.pumpAndSettle();
    expect(find.textContaining('(investments hidden)'), findsOneWidget);
  });

  testWidgets('logged from the due list: tied to that payment', (tester) async {
    final (state, store) = await startApp(tester, book: withSips());
    final d = Draft(text: 'x', date: DateTime.utc(2026, 11, 26))
      ..type = TxnType.expense
      ..amount = rupeesToPaise(2000)
      ..accountId = 'acc-hdfc-bank'
      ..description = 'SIP Contribution - 4th Set'
      ..category = 'Investment and SIP'
      ..entity = 'Personal'
      ..recurringId = 'sip-4th';
    expect(await state.saveDraft(d), isEmpty);
    final t = store.book!.txns.last;
    expect(store.book!.recurringLinks[t.id], 'sip-4th');
    // A word naming an already-paid set doesn't tie a new entry to it.
    final again = Draft(text: 'y', date: DateTime.utc(2026, 11, 26))
      ..type = TxnType.expense
      ..amount = rupeesToPaise(2000)
      ..accountId = 'acc-hdfc-bank'
      ..category = 'Investment and SIP'
      ..entity = 'Personal'
      ..recurringId = 'sip-4th';
    await state.saveDraft(again);
    final t2 = store.book!.txns.last;
    expect(store.book!.recurringLinks[t2.id], isNull);
    expect(recurringFor(store.book!, t2)!.id, 'sip-3rd');
  });

  testWidgets('the problem log keeps notes and copies them', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    state.unlock();
    await ProblemLog.instance.clear();
    ProblemLog.instance.note('Voice', 'Voice couldn\'t start');
    state.go(Section.settings);
    await tester.pumpAndSettle();
    final row = find.byKey(const Key('openProblemLog'));
    await tester.scrollUntilVisible(
      row,
      500,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.textContaining('Voice: Voice couldn\'t start'), findsOneWidget);
    await ProblemLog.instance.clear();
  });
}

String moneyExactForTest(int rupees) =>
    '₹${rupees.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}';
