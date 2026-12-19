import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/business/partner_ui.dart';
import 'package:nectar/ui/format.dart';

import 'business_app_test.dart' show bookWithBusiness;
import 'helpers.dart';

Paise r(num v) => rupeesToPaise(v);

void main() {
  testWidgets('Antcep bills for you: set its terms, tag money from it, '
      'see the statement and the cash split', (tester) async {
    final book = bookWithBusiness();
    book.txns.add(
      Txn(
        id: 'tx-antcep',
        date: d(20),
        type: TxnType.income,
        amount: r(18000),
        accountId: 'acc-hdfc-bank',
        description: 'NEFT ANTCEP DESIGNS',
      ),
    );
    final (state, store) = await startApp(tester, book: book);
    await tester.tap(find.byKey(const Key('modeBusiness')));
    await tester.pumpAndSettle();

    // GST and TDS: Antcep bills clients for you.
    state.goBiz(BizSection.tax);
    await tester.pumpAndSettle();
    final chip = find.byKey(const Key('partner-Antcep'));
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    final terms = store.book!.business.partnerFor('Antcep')!;
    expect(terms.payoutTdsPct, 0.1);
    expect(terms.holdsGst, isTrue);

    // Project fee: 5% of the price.
    await state.saveBiz(
      state.bizBook
          .project('proj-p1')!
          .copyWith(fee: const PartnerFee.percent(0.05)),
    );
    await tester.pumpAndSettle();

    // The NEFT from Antcep waits in To tag as money from Antcep.
    state.goBiz(BizSection.toTag);
    await tester.pumpAndSettle();
    expect(find.text('Money from Antcep?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tag-tx-antcep')));
    await tester.pumpAndSettle();
    expect(find.text('Reached you'), findsOneWidget);
    expect(find.text(moneyExact(r(20000))), findsOneWidget); // they paid out
    await tester.tap(find.byKey(const Key('releaseSave')));
    await tester.pumpAndSettle();
    final tag = store.book!.txns.firstWhere((t) => t.id == 'tx-antcep');
    expect(tag.business!.kind, BizTagKind.release);
    expect(tag.business!.company, 'Antcep');

    final st = partnerStatement(store.book!, 'Antcep');
    expect(st.released, r(18000));
    expect(st.releasedTds, r(2000));

    // The statement page, from GST and TDS.
    state.goBiz(BizSection.tax);
    await tester.pumpAndSettle();
    final open = find.byKey(const Key('statement-Antcep'));
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('Statement with Antcep'), findsOneWidget);
    expect(find.text('Held for you'), findsOneWidget);
    expect(find.text('Paid to you'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // P&L, Cash to you: the profit splits and adds up.
    state.goBiz(BizSection.pnl);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash to you'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cashSplitBar')), findsOneWidget);
    final p = state.biz.projects['proj-p1']!;
    final c = cashSplit(state.bizBook, p);
    expect(c.fee, roundRupee(p.selling * 0.05));
    expect(c.inHand + c.later + c.fee, c.profit);
    await tester.tap(find.text('With GST'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gstNet')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('estimates live in Pipeline, not in Profit and loss', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: bookWithBusiness());
    await tester.tap(find.byKey(const Key('modeBusiness')));
    await tester.pumpAndSettle();
    state.goBiz(BizSection.pnl);
    await tester.pumpAndSettle();
    expect(find.textContaining('Museum UI'), findsOneWidget);
    expect(find.textContaining('Kiosk app'), findsNothing);
    await tester.tap(find.byKey(const Key('toPipeline')));
    await tester.pumpAndSettle();
    expect(state.bizPage, BizSection.pipeline);
    expect(find.byKey(const Key('pipe-proj-p2')), findsOneWidget);
    expect(find.byKey(const Key('pipe-proj-p1')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the project fee shows only for a billing partner', (
    tester,
  ) async {
    final book = bookWithBusiness();
    book.business.partners['antcep'] = const PartnerTerms(company: 'Antcep');
    final (state, store) = await startApp(tester, book: book);
    await tester.tap(find.byKey(const Key('modeBusiness')));
    await tester.pumpAndSettle();
    state.goBiz(BizSection.projects, project: 'proj-p1');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('editProject')));
    await tester.pumpAndSettle();
    final kind = find.byKey(const Key('feeKind'));
    await tester.ensureVisible(kind);
    await tester.tap(kind);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fixed amount').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('feeValue')), '8000');
    await tester.tap(find.byKey(const Key('bizSave')));
    await tester.pumpAndSettle();
    final fee = store.book!.business.project('proj-p1')!.fee;
    expect(fee.kind, FeeKind.fixed);
    expect(fee.amount, r(8000));
    expect(tester.takeException(), isNull);
  });

  test('the statement exports as Excel and PDF', () async {
    final book = bookWithBusiness();
    book.business.partners['antcep'] = const PartnerTerms(company: 'Antcep');
    final st = partnerStatement(book, 'Antcep');
    final made = DateTime.utc(2026, 12, 12);
    final xlsx = buildStatementXlsx(st, made);
    final tabs = tabsFromXlsx(xlsx);
    expect(tabs.keys, containsAll(['Summary', 'Projects', 'Movements']));
    final pdf = await buildStatementPdf(st, made);
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
  });
}
