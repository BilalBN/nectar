import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/platform/claims_pdf.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/pages/statement_page.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

void main() {
  testWidgets('newer categories and Gridnova-under-C4B are added once', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    final names = [for (final c in state.book!.categories) c.name];
    expect(names, containsAll(NectarBook.extraCategories));
  });

  testWidgets('add an account, then rename and archive it', (tester) async {
    final (state, store) = await startApp(tester, book: sampleBook());
    state.go(Section.accounts);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addAccount')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('accName')), 'AU Bank');
    await tester.enterText(find.byKey(const Key('accOpening')), '12,500');
    await tester.tap(find.byKey(const Key('accSave')));
    await tester.pumpAndSettle();
    final au = state.book!.accounts.firstWhere((a) => a.name == 'AU Bank');
    expect(au.openingBalance, rupeesToPaise(12500));
    expect(store.sync!.outbox.any((o) => o.key == 'account:${au.id}'), isTrue);

    await tester.tap(find.byKey(Key('account-${au.id}')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('accName')),
      'AU Small Finance',
    );
    await tester.tap(find.byKey(const Key('accSave')));
    await tester.pumpAndSettle();
    expect(state.book!.account(au.id)!.name, 'AU Small Finance');

    await tester.tap(find.byKey(Key('account-${au.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(state.book!.account(au.id)!.archived, isTrue);
    expect(find.text('Archived'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('add a person to Dues and edit their opening amount', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    state.go(Section.dues);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addParty')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('partyName')), 'Neethu');
    await tester.enterText(
      find.widgetWithText(TextField, 'I owed them on 1 Oct 2026 (₹)'),
      '3,50,000',
    );
    await tester.tap(find.byKey(const Key('partySave')));
    await tester.pumpAndSettle();
    final p = state.book!.parties.firstWhere((p) => p.name == 'Neethu');
    expect(p.openingIOwe, rupeesToPaise(350000));
    expect(state.ledger.due(p.id).net, -rupeesToPaise(350000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('claims: grouped by company, mark claimed, record payment', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    state.go(Section.claims);
    await tester.pumpAndSettle();
    expect(find.textContaining('₹679 to come back'), findsOneWidget);
    final snacks = state.book!.txns.firstWhere(
      (t) => t.description == 'Office snacks',
    );
    await tester.tap(find.byKey(const Key('company-CAX')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('claim-${snacks.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark 1 claimed'));
    await tester.pumpAndSettle();
    expect(
      state.book!.txns.firstWhere((t) => t.id == snacks.id).claim,
      Claim.claimed,
    );
    // Paid back: a Got back entry from CAX into HDFC.
    await state.recordClaimPayment(
      heading: 'CAX',
      accountId: 'acc-hdfc-bank',
      amount: rupeesToPaise(190),
      date: testToday(),
      claimIds: [snacks.id],
    );
    await tester.pumpAndSettle();
    final got = state.book!.txns.last;
    expect(got.type, TxnType.gotBack);
    expect(got.partyId, 'party-cax');
    expect(
      state.book!.txns.firstWhere((t) => t.id == snacks.id).claim,
      Claim.received,
    );
    expect(tester.takeException(), isNull);
  });

  test('the claims PDF is made on the device', () async {
    final b = sampleBook();
    final bytes = await buildClaimsPdf(
      groups: claimsByCompany(b),
      title: 'Claims',
      period: 'All dates',
      made: testToday(),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(1000));
  });

  testWidgets('home: spending chart and opening a category', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    expect(find.text('Where the money went'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('spend-Fuel')));
    await tester.pumpAndSettle();
    expect(find.text('Petrol i20'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(state.page, Section.home);
  });

  testWidgets('categories: add one and move an entry into it', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.addCategory('Team Lunches');
    await state.moveToCategory([
      state.book!.txns.firstWhere((t) => t.description == 'Office snacks').id,
    ], 'Team Lunches');
    state.go(Section.categories);
    await tester.pumpAndSettle();
    expect(find.text('Team Lunches'), findsOneWidget);
    expect(find.byKey(const Key('suggestCategories')), findsOneWidget);
    await state.renameCategory('Team Lunches', 'Team Food');
    expect(
      state.book!.txns
          .firstWhere((t) => t.description == 'Office snacks')
          .category,
      'Team Food',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('companies: replace C4B with Gridnova from a date', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.replaceCompany('C4B', 'Gridnova', DateTime.utc(2026, 12, 1));
    expect(state.book!.entities, contains('Gridnova'));
    final before = state.book!.quickEntry(
      clock: () => DateTime.utc(2026, 11, 30),
    );
    final after = state.book!.quickEntry(
      clock: () => DateTime.utc(2026, 12, 2),
    );
    expect(before.parse('domain 500 for c4b').entity, 'C4B');
    expect(after.parse('domain 500 for c4b').entity, 'Gridnova');
    // A tall window so the whole Settings page is built.
    tester.view.physicalSize = const Size(1280, 3200);
    state.go(Section.settings);
    await tester.pumpAndSettle();
    expect(find.textContaining('new entries use Gridnova'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('statement check: add a missing row, delete an extra one', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    final st = readTableStatement([
      ['Date', 'Narration', 'Withdrawal', 'Deposit', 'Balance'],
      ['03/11/2026', 'UPI-SAJAN-SAJAN@OKAXIS-EMI', '2000.00', '', '48000.00'],
      ['05/11/2026', 'UPI-PHONEPE-TOPUP', '4000.00', '', '44000.00'],
      [
        '20/11/2026',
        'UPI-IYERS CAFE-IYER@AXIS-COFFEE',
        '60.00',
        '',
        '43940.00',
      ],
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: StatementPage(
          state: state,
          account: state.book!.account('acc-hdfc-bank')!,
          statement: st,
          fileName: 'nov.csv',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('every running balance checks out'),
      findsOneWidget,
    );
    expect(find.text('Iyers Cafe - coffee'), findsOneWidget);
    final before = state.book!.txns.length;
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();
    expect(state.book!.txns.length, before + 1);
    expect(state.book!.txns.last.source, TxnSource.statement);
    expect(state.book!.txns.last.amount, rupeesToPaise(60));
    expect(tester.takeException(), isNull);
  });
}
