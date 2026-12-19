import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/state/sheets_sync.dart';

import 'helpers.dart';

const _key =
    '{"type":"service_account","client_email":"nectar@demo.iam.gserviceaccount.com"}';

void main() {
  testWidgets('edit a Nectar entry\'s description in the sheet, take it', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    final book = state.book!;
    final adapter = LogAdapter(book);
    final head = adapter.inputs;
    final mem = MemorySheets({
      'Log': TabSnapshot('Log', [
        head,
        for (final t in book.txns)
          [for (final h in head) toCell(adapter.toCells(t)[h])],
      ]),
    });
    state.sheets = SheetsSync(state, service: (_, _) => mem);
    await state.sheets.setKey(_key);
    await state.sheets.link(
      SheetBook.personal,
      'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit',
    );
    await state.sheets.syncNow();

    // A new entry made in Nectar.
    final d = Draft(text: 'Coffee 120 from HDFC', date: state.today)
      ..amount = rupeesToPaise(120)
      ..accountId = book.accounts.first.id
      ..description = 'Coffee'
      ..category = 'Food and Dining'
      ..entity = 'Personal';
    await state.saveDraft(d);
    await state.sheets.syncNow();
    final g = mem.grids['Log']!;
    final row = g.indexWhere((r) => r.length > 2 && r[2] == 'Coffee');
    expect(row, greaterThan(0));
    final id = g[row][head.length] as String;

    // You change the description in the sheet.
    g[row][2] = 'Coffee with Sajan';
    await state.sheets.syncNow();
    expect(state.sheets.incoming, hasLength(1));

    state.go(Section.settings);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('sheetsReview')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sheetsReview')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Use the sheet'));
    await tester.pumpAndSettle();
    final t = state.book!.txns.firstWhere((x) => x.id == id);
    expect(t.description, 'Coffee with Sajan');
  });
}
