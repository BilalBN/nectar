import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/state/sheets_sync.dart';

import 'helpers.dart';

const _key =
    '{"type":"service_account","client_email":"nectar@demo.iam.gserviceaccount.com"}';

void main() {
  testWidgets('Google Sheets: link, sync, approve a sheet change', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    final book = state.book!;
    // A copy of the Log that has what Nectar has.
    final adapter = LogAdapter(book);
    final head = adapter.inputs;
    final rows = <List<Object?>>[
      head,
      for (final t in book.txns)
        [for (final h in head) toCell(adapter.toCells(t)[h])],
    ];
    final mem = MemorySheets({'Log': TabSnapshot('Log', rows)});
    state.sheets = SheetsSync(state, service: (_, _) => mem);

    state.go(Section.settings);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sheetsPanel')), findsOneWidget);
    expect(await state.sheets.setKey('{"nope":1}'), isNull);
    expect(
      await state.sheets.setKey(_key),
      'nectar@demo.iam.gserviceaccount.com',
    );
    await state.sheets.link(
      SheetBook.personal,
      'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('sheetsSyncNow')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sheetsSyncNow')));
    await tester.pumpAndSettle();
    expect(state.sheets.error, isNull);
    expect(state.sheets.incoming, isEmpty);
    final g = mem.grids['Log']!;
    expect(g[0][head.length], idHeader);

    // You fix an amount in the sheet.
    final t = book.txns.first;
    g[1][3] = (t.amount / 100) + 10;
    await state.sheets.syncNow();
    await tester.pumpAndSettle();
    expect(state.sheets.incoming, hasLength(1));
    await tester.ensureVisible(find.byKey(const Key('sheetsReview')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sheetsReview')));
    await tester.pumpAndSettle();
    expect(find.text('Changed in the sheet'), findsOneWidget);
    await tester.tap(find.textContaining('Use the sheet'));
    await tester.pumpAndSettle();
    expect(
      state.book!.txns.firstWhere((x) => x.id == t.id).amount,
      t.amount + 1000,
    );
    expect(state.sheets.incoming, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
