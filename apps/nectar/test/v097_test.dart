// 0.9.7: Settings stays in Business; transfers into a ledger account go into
// the ledger once; linked accounts open from Business → Accounts.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar_core/nectar_core.dart';

import 'business_app_test.dart' show bookWithBusiness;
import 'helpers.dart';

Paise r(num v) => rupeesToPaise(v);

NectarBook withForward({bool typed = false}) {
  final b = bookWithBusiness();
  b.business.accounts.add(
    BizAccount(
      id: 'bacc-sree',
      name: 'Srilekshmi Amal Kotak',
      ownership: Ownership.thirdParty,
    ),
  );
  b.business.transfers.add(
    BizTransfer(
      id: 'x1',
      date: DateTime.utc(2026, 11, 15),
      fromId: 'bacc-sree',
      toId: ledgerBizId('acc-hdfc-bank'),
      amount: r(54000),
      projectId: 'proj-p1',
    ),
  );
  if (typed) {
    b.txns.add(
      Txn(
        id: 'typed',
        date: DateTime.utc(2026, 11, 16),
        type: TxnType.income,
        amount: r(54000),
        accountId: 'acc-hdfc-bank',
        description: 'Museum money via Sree',
        category: 'Client or Vendor Payment',
        entity: 'Antcep',
      ),
    );
  }
  return b;
}

void main() {
  for (final phone in [false, true]) {
    testWidgets('Settings from Business stays in Business (phone: $phone)', (
      tester,
    ) async {
      final (state, _) = await startApp(
        tester,
        book: bookWithBusiness(),
        size: phone ? const Size(390, 844) : const Size(1280, 820),
      );
      await state.setBusinessMode(true);
      await tester.pumpAndSettle();
      if (phone) {
        await tester.tap(find.text('More').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Settings').last);
      } else {
        await tester.tap(find.byKey(const Key('biznav-settings')));
      }
      await tester.pumpAndSettle();
      expect(state.businessMode, isTrue);
      expect(state.bizPage, BizSection.settings);
      expect(find.byKey(const Key('appVersion')), findsNothing); // far down
      expect(find.textContaining('Appearance'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('To tag: a transfer into a ledger account goes in once', (
    tester,
  ) async {
    final (state, store) = await startApp(tester, book: withForward());
    await state.setBusinessMode(true);
    state.goBiz(BizSection.toTag);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('move-x1')), findsOneWidget);
    expect(find.text('Srilekshmi Amal Kotak → HDFC Bank'), findsOneWidget);
    final before = state.ledger.balance('acc-hdfc-bank');
    await tester.tap(find.byKey(const Key('addMove-x1')));
    await tester.pumpAndSettle();
    final b = store.book!;
    expect(b.business.transfers, isEmpty);
    final t = b.txns.singleWhere(
      (x) => x.business?.kind == BizTagKind.transfer,
    );
    expect(t.type, TxnType.income);
    expect(t.amount, r(54000));
    expect(t.description, 'Museum UI - from Srilekshmi Amal Kotak');
    expect(state.ledger.balance('acc-hdfc-bank'), before + r(54000));
    expect(state.bizTodo.transfers, isEmpty);
    // The business side still has the transfer, once.
    expect(state.bizBook.transfers.single.fromId, 'bacc-sree');
    expect(find.byKey(const Key('move-x1')), findsNothing);
  });

  testWidgets('To tag: the entry you typed is used, not doubled', (
    tester,
  ) async {
    final (state, store) = await startApp(
      tester,
      book: withForward(typed: true),
    );
    await state.setBusinessMode(true);
    state.goBiz(BizSection.toTag);
    await tester.pumpAndSettle();
    expect(find.textContaining('Museum money via Sree'), findsOneWidget);
    expect(find.byKey(const Key('tag-typed')), findsNothing);
    final count = store.book!.txns.length;
    await tester.tap(find.byKey(const Key('useMove-x1')));
    await tester.pumpAndSettle();
    final b = store.book!;
    expect(b.txns.length, count);
    expect(
      b.txns.firstWhere((x) => x.id == 'typed').business!.account,
      'bacc-sree',
    );
    expect(
      b.txns.firstWhere((x) => x.id == 'typed').description,
      'Museum money via Sree',
    );
    expect(b.business.transfers, isEmpty);
  });

  testWidgets('a new transfer into a ledger account is written there', (
    tester,
  ) async {
    final (state, store) = await startApp(tester, book: withForward());
    final before = store.book!.txns.length;
    await state.saveBiz(
      BizTransfer(
        id: 'new',
        date: DateTime.utc(2026, 11, 20),
        fromId: 'bacc-sree',
        toId: ledgerBizId('acc-hdfc-bank'),
        amount: r(1000),
      ),
    );
    final b = store.book!;
    expect(b.txns.length, before + 1);
    expect(b.business.transfers.map((x) => x.id), ['x1']);
    // Between two business-only accounts: stays on the business side.
    await state.saveBiz(
      BizTransfer(
        id: 'biz',
        date: DateTime.utc(2026, 11, 21),
        fromId: 'bacc-sree',
        toId: 'bacc-antcep',
        amount: r(500),
      ),
    );
    expect(store.book!.business.transfers.map((x) => x.id), ['x1', 'biz']);
  });

  testWidgets('Business → Accounts: ledger accounts are labelled and open', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: withForward());
    await state.setBusinessMode(true);
    state.goBiz(BizSection.accounts);
    await tester.pumpAndSettle();
    expect(find.text('In your personal ledger'), findsOneWidget);
    await tester.tap(find.byKey(Key('bizacc-${ledgerBizId('acc-hdfc-bank')}')));
    await tester.pumpAndSettle();
    // HDFC's tracker copy ("Bilal - HDFC") opens, with its ledger link.
    expect(find.text('Same account in my ledger'), findsOneWidget);
  });
}
