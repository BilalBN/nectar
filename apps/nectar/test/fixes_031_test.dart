import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/state/store.dart';
import 'package:nectar/ui/pages/statement_page.dart';
import 'package:nectar/ui/widgets.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

void main() {
  test('locks again after time away, not after a short trip', () async {
    var now = DateTime.utc(2026, 12, 7, 10);
    final state = AppState(
      MemoryStore(sampleBook())..prefs = {'lock': true, 'lockAfter': 5},
      clock: () => now,
      autoSync: false,
    );
    await state.load();
    expect(state.locked, isTrue); // at start
    state.unlock();

    state.left();
    now = now.add(const Duration(minutes: 2));
    state.resumed();
    expect(state.locked, isFalse);

    state.left();
    now = now.add(const Duration(minutes: 6));
    state.resumed();
    expect(state.locked, isTrue);
    state.unlock();

    // The fingerprint prompt's own trip to the background doesn't count.
    state.authEnded = now;
    state.left();
    now = now.add(const Duration(seconds: 1));
    state.resumed();
    expect(state.locked, isFalse);
  });

  testWidgets('Home shows what you chose, in the same size boxes', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    expect(find.text('Card outstanding'), findsOneWidget);
    final sizes = {
      for (final e in tester.widgetList<StatTile>(find.byType(StatTile)))
        tester.getSize(find.byWidget(e)).height,
    };
    expect(sizes, hasLength(1));
    await state.setPref('home', ['money', 'recent']);
    await tester.pumpAndSettle();
    expect(find.text('Card outstanding'), findsNothing);
    expect(find.textContaining('Money held'), findsOneWidget);
    expect(find.text('Recent'), findsOneWidget);
    expect(find.byKey(const Key('customiseHome')), findsOneWidget);
  });

  testWidgets('statement: investments by month, and a payment on another '
      'account moved here', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bank = Account(
      id: 'acc-hdfc',
      name: 'HDFC Bank',
      kind: AccountKind.bank,
    );
    final card = Account(
      id: 'acc-card',
      name: 'HDFC RuPay CC',
      kind: AccountKind.creditCard,
    );
    final book = NectarBook(
      startDate: DateTime.utc(2026, 11, 1),
      accounts: [bank, card],
      categories: [Category('Investment and SIP'), Category('Medical')],
      txns: [
        Txn(
          id: 'sip',
          date: DateTime.utc(2026, 11, 1),
          type: TxnType.expense,
          amount: rupeesToPaise(5000),
          accountId: bank.id,
          description: 'SIP Investment',
          category: 'Investment and SIP',
        ),
        Txn(
          id: 'med',
          date: DateTime.utc(2026, 11, 3),
          type: TxnType.expense,
          amount: rupeesToPaise(180),
          accountId: card.id,
          description: 'Ram Medicals',
          category: 'Medical',
        ),
      ],
    );
    final state = AppState(
      MemoryStore(book),
      clock: testToday,
      autoSync: false,
    );
    await state.load();
    final st = readTableStatement([
      ['Date', 'Narration', 'Withdrawal', 'Deposit', 'Balance'],
      [
        '01/11/2026',
        'UPI-AUTOPAY-INDIAN CLEARING CORP-ICCL',
        '1500.00',
        '',
        '8500.00',
      ],
      [
        '02/11/2026',
        'UPI-AUTOPAY-INDIAN CLEARING CORP-ICCL',
        '1000.00',
        '',
        '7500.00',
      ],
      [
        '03/11/2026',
        'UPI-RAM MEDICAL-RAM@PTY-MEDICINE',
        '180.00',
        '',
        '7320.00',
      ],
      [
        '08/11/2026',
        'UPI-AUTOPAY-INDIAN CLEARING CORP-ICCL',
        '1500.00',
        '',
        '5820.00',
      ],
      [
        '15/11/2026',
        'UPI-AUTOPAY-INDIAN CLEARING CORP-ICCL',
        '1000.00',
        '',
        '4820.00',
      ],
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: StatementPage(
          state: state,
          account: bank,
          statement: st,
          fileName: 'nov.csv',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Investments, Nov 2026'), findsOneWidget);
    expect(find.text('Agrees'), findsOneWidget);
    expect(find.text('In Nectar on HDFC RuPay CC'), findsOneWidget);
    await tester.tap(find.text('Move here'));
    await tester.pumpAndSettle();
    expect(
      state.book!.txns.firstWhere((t) => t.id == 'med').accountId,
      bank.id,
    );
    expect(find.text('Moved here'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone: the quick-add box and forms stay above the keyboard', (
    tester,
  ) async {
    final (state, _) = await startApp(
      tester,
      book: sampleBook(),
      size: const Size(390, 844),
    );
    expect(find.byType(NavigationBar), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    // The tab bar steps aside; the box sits right above the keyboard.
    expect(find.byType(NavigationBar), findsNothing);
    final box = tester.getRect(find.byKey(const Key('phoneQuickAdd')));
    expect(box.bottom, lessThanOrEqualTo(844 - 300));

    // A full-screen form: its Save button too.
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addButton')));
    await tester.pumpAndSettle();
    final entry = find.text('Fill in the form');
    if (entry.evaluate().isNotEmpty) {
      await tester.tap(entry.first);
      await tester.pumpAndSettle();
    }
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final save = find.byType(FilledButton).last;
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(844 - 300));
    expect(state.locked, isFalse);
  });
}
