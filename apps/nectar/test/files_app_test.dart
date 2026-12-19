import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/pages/settings_page.dart';
import 'package:nectar_core/nectar_core.dart';

import 'business_app_test.dart' show bookWithBusiness;
import 'helpers.dart';

/// A tiny real PNG (1x1), so the viewer has a picture to show.
const _png = [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 248, 207, 192, 240, 31, 0, 5, 0, 1, 255, 137, 153, 61, 29, 0,
  0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
];

void main() {
  testWidgets('a bill on a ledger entry: shown, opened, removed', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('nectar-files');
    addTearDown(() => dir.deleteSync(recursive: true));
    final (state, store) = await startApp(
      tester,
      book: sampleBook(),
      filesDir: dir,
    );
    final t = state.book!.txns.first;
    Attachment? a;
    Object? err;
    await tester.runAsync(() async {
      try {
        a = await state.files.add('txn:${t.id}', 'IMG_2041.png', _png);
        await state.files.process();
      } catch (e, st) {
        err = '$e\n$st';
      }
    });
    expect(err, isNull);
    // The same file on the same entry is kept once.
    await tester.runAsync(
      () => state.files.add('txn:${t.id}', 'again.png', _png),
    );
    expect(store.book!.attachments, hasLength(1));
    await tester.runAsync(() => state.files.process());

    state.go(Section.ledger);
    state.selectedTxnId = t.id;
    await tester.pumpAndSettle();
    final chip = find.byKey(Key('file-${a!.id}'));
    expect(chip, findsOneWidget);
    expect(find.byKey(const Key('attachFile')), findsWidgets);
    expect(find.byIcon(Icons.attach_file), findsWidgets);

    await tester.tap(chip);
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.text('IMG_2041.png'), findsWidgets);
    expect(find.textContaining('Only here for now'), findsOneWidget);

    await tester.tap(find.byKey(const Key('removeFile')));
    await tester.pumpAndSettle();
    expect(find.text('Remove IMG_2041.png?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    // (File work needs real time, which a widget test only has here.)
    await tester.runAsync(() => state.files.remove(a!));
    await tester.pumpAndSettle();
    expect(store.book!.attachments, isEmpty);
    expect(chip, findsNothing);
    expect(dir.listSync(), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings: bills and files, and a document with its file', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('nectar-files');
    addTearDown(() => dir.deleteSync(recursive: true));
    final (state, _) = await startApp(
      tester,
      book: bookWithBusiness(),
      filesDir: dir,
    );
    state.go(Section.settings);
    await tester.pumpAndSettle();
    // Settings is longer on a Mac (Sheets and voice settings): scroll to it.
    final panel = find.byKey(const Key('filesSettings'));
    await tester.scrollUntilVisible(
      panel,
      400,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Bills and files'), findsOneWidget);
    expect(find.text('0 files, all in Google Drive'), findsOneWidget);

    // A vendor invoice tracked on a project, with its PDF.
    final doc = BizDocument(
      id: 'd1',
      projectId: 'proj-p1',
      type: DocType.vendorInvoice,
      number: 'INV-9',
      vendorId: 'vendor-studio',
    );
    await state.saveBiz(doc);
    await tester.runAsync(() async {
      await state.files.add('bdoc:d1', 'INV-9.pdf', '%PDF-1.4'.codeUnits);
      await state.files.process();
    });
    await tester.tap(find.byKey(const Key('modeBusiness')).first);
    await tester.pumpAndSettle();
    state.goBiz(BizSection.projects, project: 'proj-p1');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.attach_file), findsOneWidget);
    final row = find.text('Vendor invoice INV-9');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('docFiles')), findsOneWidget);
    expect(find.text('INV-9.pdf'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
