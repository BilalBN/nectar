import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import 'package:nectar/state/app_state.dart';

import 'helpers.dart';

Paise r(num v) => rupeesToPaise(v);

/// Two projects: one live (approved, paid in part) and one still an
/// estimate. "Bilal - HDFC" is HDFC Bank in the personal ledger.
NectarBook bookWithBusiness() {
  final b = sampleBook();
  b.business = BusinessBook(
    gstRegistered: {'Antcep'},
    accounts: [
      BizAccount(
        id: 'bacc-antcep',
        name: 'Antcep - Current',
        ownership: Ownership.company,
      ),
      BizAccount(
        id: 'bacc-hdfc',
        name: 'Bilal - HDFC',
        ledgerAccountId: 'acc-hdfc-bank',
      ),
    ],
    vendors: [Vendor(id: 'vendor-studio', name: 'Studio', defaultTdsPct: 0.1)],
    projects: [
      Project(
        id: 'proj-p1',
        code: 'P-1',
        name: 'Museum UI',
        company: 'Antcep',
        client: 'CAX',
        status: ProjectStatus.confirmed,
        clientGstPct: 0.18,
        tdsPct: 0.1,
      ),
      Project(id: 'proj-p2', code: 'P-2', name: 'Kiosk app', company: 'Antcep'),
    ],
    lines: [
      CostLine(
        id: 'l1',
        projectId: 'proj-p1',
        item: 'Wall',
        vendorId: 'vendor-studio',
        status: LineStatus.approved,
        cost: r(100000),
        vendorGstPct: 0.18,
        markupPct: 0.4,
      ),
      CostLine(
        id: 'l2',
        projectId: 'proj-p2',
        item: 'App',
        vendorId: 'vendor-studio',
        cost: r(50000),
        markupPct: 0.5,
      ),
    ],
    receipts: [
      ClientReceipt(
        id: 'rc1',
        projectId: 'proj-p1',
        date: DateTime.utc(2026, 11, 2),
        amount: r(54000),
        accountId: 'bacc-antcep',
        invoiceBase: r(50000),
        gstPct: 0.18,
        tdsPct: 0.1,
      ),
    ],
  );
  return b;
}

void main() {
  testWidgets('Mac: switch to Business, plain dashboard, approve an '
      'estimate, pay a vendor by typing', (tester) async {
    final (state, store) = await startApp(tester, book: bookWithBusiness());
    await tester.tap(find.byKey(const Key('modeBusiness')));
    await tester.pumpAndSettle();
    expect(state.businessMode, isTrue);
    expect(find.text('To collect from clients'), findsOneWidget);
    expect(find.byKey(const Key('keepAfterTax')), findsOneWidget);
    expect(find.text('Government owes you'), findsOneWidget);

    // P-2 is an estimate: approve it.
    state.goBiz(BizSection.projects, project: 'proj-p2');
    await tester.pumpAndSettle();
    expect(find.text('Estimate'), findsWidgets);
    await tester.tap(find.byKey(const Key('approveEstimate')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('poNumber')), 'PO-77');
    await tester.tap(find.byKey(const Key('confirmApprove')));
    await tester.pumpAndSettle();
    final b = store.book!.business;
    expect(b.line('l2')!.status, LineStatus.approved);
    expect(b.project('proj-p2')!.status, ProjectStatus.confirmed);
    expect(b.documents.single.number, 'PO-77');
    expect(find.byKey(const Key('addInvoice')), findsOneWidget);

    // "Paid Studio 9000 for P-1 from HDFC": the form opens filled in.
    final before = store.book!.txns.length;
    await tester.enterText(
      find.byKey(const Key('bizQuickAdd')),
      'Paid Studio 9000 for P-1 from HDFC',
    );
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(find.text('Pay a vendor'), findsWidgets);
    await tester.tap(find.byKey(const Key('bizSave')));
    await tester.pumpAndSettle();
    // HDFC is in your ledger: the payment is kept once, as a tagged entry.
    expect(store.book!.business.payments, isEmpty);
    expect(store.book!.txns.length, before + 1);
    final t = store.book!.txns.last;
    expect(t.amount, r(9000)); // what left the bank
    expect(t.business!.vendorId, 'vendor-studio');
    expect(t.business!.lineId, 'l1');
    final p = state.bizBook.payments.single;
    expect(p.id, 'txn:${t.id}');
    expect(p.net, r(9000));
    expect(p.tds, greaterThan(0)); // the vendor's usual 10%
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone: business tabs and More draw cleanly', (tester) async {
    final (state, _) = await startApp(
      tester,
      book: bookWithBusiness(),
      size: const Size(390, 844),
    );
    await tester.tap(find.byKey(const Key('modeBusiness')));
    await tester.pumpAndSettle();
    for (final tab in ['Projects', 'Money', 'Vendors', 'More', 'Home']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    for (final p in ['tax', 'accounts', 'toTag']) {
      await tester.tap(find.byKey(Key('bizmore-$p')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: p);
      await tester.tap(find.text('More').first);
      await tester.pumpAndSettle();
    }
    state.goBiz(BizSection.projects, project: 'proj-p1');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('projCollected')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('modePersonal')).first);
    await tester.pumpAndSettle();
    expect(state.businessMode, isFalse);
  });

  testWidgets('To tag: settle the tracker with the bank, and a loan that '
      'was business', (tester) async {
    final book = bookWithBusiness();
    book.parties.add(Party(id: 'party-studio', name: 'Studio'));
    book.business.payments.add(
      VendorPayment(
        id: 'vp-sheet',
        projectId: 'proj-p1',
        date: d(5),
        vendorId: 'vendor-studio',
        lineId: 'l1',
        base: r(20000),
        accountId: 'bacc-hdfc',
      ),
    );
    Txn t(String id, int day, num amount, String what, [TxnType? type]) =>
        Txn(
          id: id,
          date: d(day),
          type: type ?? TxnType.expense,
          amount: r(amount),
          accountId: 'acc-hdfc-bank',
          description: what,
          partyId: type == TxnType.lent ? 'party-studio' : null,
        );
    book.txns.addAll([
      t('m1', 5, 8000, 'Studio wall'),
      t('m2', 12, 12000, 'Paid Studio'),
      t('lent1', 15, 5000, 'Studio', TxnType.lent),
    ]);
    final (state, store) = await startApp(tester, book: book);
    await tester.tap(find.byKey(const Key('modeBusiness')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('needsYou')), findsOneWidget);
    expect(find.byKey(const Key('pipeline')), findsOneWidget);
    expect(tester.takeException(), isNull);

    state.goBiz(BizSection.toTag);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final key = 'pay|vendor-studio|proj-p1';
    await tester.tap(find.byKey(Key('useBank-$key')));
    await tester.pumpAndSettle();
    final b = store.book!;
    expect(b.business.payments, isEmpty);
    expect(
      b.txns.where((x) => x.business?.vendorId == 'vendor-studio'),
      hasLength(2),
    );
    expect(state.biz.vendors['vendor-studio']!.paid, r(20000));

    // The loan to Studio was really a payment for the work.
    await tester.tap(find.byKey(const Key('tag-lent1')));
    await tester.pumpAndSettle();
    expect(find.text('This was a vendor payment'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bizSave')));
    await tester.pumpAndSettle();
    var lent = store.book!.txns.firstWhere((x) => x.id == 'lent1');
    expect(lent.type, TxnType.expense);
    expect(lent.amount, r(5000));
    expect(lent.business!.wasType, TxnType.lent);
    // 5,000 from the bank, with the line's 18% GST and Studio's 10% TDS.
    expect(state.biz.vendors['vendor-studio']!.paid, r(20000) + r(5463));

    // And back again.
    await state.untagTxn('lent1');
    lent = store.book!.txns.firstWhere((x) => x.id == 'lent1');
    expect(lent.type, TxnType.lent);
    expect(lent.business, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Profit and loss: projects, what you keep, TDS and where',
      (tester) async {
    final book = bookWithBusiness();
    book.business.payments.add(
      VendorPayment(
        id: 'vp-tds',
        projectId: 'proj-p1',
        date: d(5),
        vendorId: 'vendor-studio',
        lineId: 'l1',
        base: r(10000),
        tdsPct: 0.1,
        accountId: 'bacc-antcep',
      ),
    );
    final (state, store) = await startApp(tester, book: book);
    await tester.tap(find.byKey(const Key('modeBusiness')));
    await tester.pumpAndSettle();
    state.goBiz(BizSection.pnl);
    await tester.pumpAndSettle();
    expect(find.text('Profit and loss'), findsWidgets);
    expect(find.byKey(const Key('pnlTable')), findsOneWidget);
    expect(find.byKey(const Key('holdToday')), findsOneWidget);
    expect(find.byKey(const Key('holdAtEnd')), findsOneWidget);
    final f = state.biz;
    expect(f.inBankAtEnd + f.clientTdsAtEnd, f.netMargin);

    final month = f.vendorTdsDue.single.key;
    final row = find.byKey(Key('tdsMonth-$month'));
    await tester.dragUntilVisible(
      row,
      find.byType(ListView).last,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    final mark = find.byKey(Key('tdsDeposit-$month'));
    await tester.ensureVisible(mark);
    await tester.pumpAndSettle();
    await tester.tap(mark);
    await tester.pumpAndSettle();
    expect(store.book!.business.tdsDeposited, contains(month));
    expect(state.biz.vendorTdsOpen, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mac: the Lock button locks right away', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    expect(find.byKey(const Key('lockButton')), findsNothing); // lock is off
    await state.setPref('lock', true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lockButton')));
    await tester.pumpAndSettle();
    expect(state.locked, isTrue);
  });
}
