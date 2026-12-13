// 0.8.2: bills on a new entry, bills in the claims PDF, the version in
// Settings, and a quiet lock after ⌘L.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:nectar/platform/claim_bills.dart';
import 'package:nectar/platform/claims_pdf.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/attachments.dart';
import 'package:nectar/ui/pages/settings_page.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

/// A big "phone photo" of a bill.
Uint8List photo() {
  final i = img.Image(width: 3000, height: 4000);
  img.fill(i, color: img.ColorRgb8(250, 250, 245));
  for (var y = 200; y < 3800; y += 120) {
    img.drawLine(
      i,
      x1: 200,
      y1: y,
      x2: 2800,
      y2: y,
      color: img.ColorRgb8(20, 20, 20),
      thickness: 8,
    );
  }
  return img.encodeJpg(i, quality: 95);
}

void main() {
  testWidgets('a bill attached on the New entry form stays with the entry', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('nectar-files');
    addTearDown(() => dir.deleteSync(recursive: true));
    final (state, store) = await startApp(
      tester,
      book: sampleBook(),
      filesDir: dir,
    );
    await state.setPref('lock', false);
    await tester.enterText(
      find.byKey(const Key('quickAdd')),
      'lunch 300 on octane',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('moreDetails')));
    await tester.pumpAndSettle();
    final strip = tester.widget<FilesStrip>(
      find.byKey(const Key('newEntryFiles')),
    );
    expect(strip.owner, startsWith('txn:'));
    await tester.runAsync(() async {
      await state.files.add(strip.owner, 'lunch.jpg', [1, 2, 3]);
      await state.files.process();
    });
    await tester.pumpAndSettle();
    expect(find.text('lunch.jpg'), findsOneWidget);
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    final t = store.book!.txns.last;
    expect(t.description.toLowerCase(), contains('lunch'));
    expect(strip.owner, 'txn:${t.id}');
    expect(store.book!.filesFor('txn:${t.id}').single.name, 'lunch.jpg');
  });

  test('a photo is shrunk for the report unless high quality is asked', () {
    final big = photo();
    final small = photoForReport((big, false))!;
    final s = img.decodeJpg(small)!;
    expect(s.height, 1600);
    expect(s.width, 1200);
    expect(small.length, lessThan(big.length));
    final hq = img.decodeJpg(photoForReport((big, true))!)!;
    expect(hq.height, 4000);
    expect(photoForReport((Uint8List.fromList([1, 2, 3]), false)), isNull);
  });

  test('the claims PDF carries the bills after the table', () async {
    final book = sampleBook();
    final groups = claimsByCompany(book);
    final e = groups.first.entries.first;
    final page = photoForReport((photo(), false))!;
    final plain = await buildClaimsPdf(
      groups: groups,
      title: 'Claims',
      period: 'All dates',
      made: DateTime.utc(2026, 12, 14),
    );
    final withBills = await buildClaimsPdf(
      groups: groups,
      title: 'Claims',
      period: 'All dates',
      made: DateTime.utc(2026, 12, 14),
      bills: [
        ClaimBill(no: 1, entry: e, name: 'bill.jpg', pages: [page]),
        ClaimBill(no: 2, entry: e, name: 'bill.docx', note: 'Word file'),
      ],
    );
    expect(withBills.length, greaterThan(plain.length + page.length ~/ 2));
    final text = String.fromCharCodes(withBills);
    // Pages: the table, one bill page, and the "not shown" list.
    expect(RegExp(r'/Type\s*/Page\b').allMatches(text).length, 3);
  });

  testWidgets('Settings shows the version', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    state.unlock();
    state.appVersion = '0.8.2 (build 14)';
    state.go(Section.settings);
    await tester.pumpAndSettle();
    final v = find.byKey(const Key('appVersion'));
    await tester.scrollUntilVisible(
      v,
      500,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Nectar 0.8.2 (build 14)'), findsOneWidget);
  });

  testWidgets('⌘L locks without asking for the fingerprint', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', true);
    state.unlock();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(state.locked, isTrue);
    expect(state.lockedByHand, isTrue);
    expect(state.authenticating, isFalse, reason: 'no fingerprint prompt');
    expect(find.text('Press Enter or click Unlock'), findsOneWidget);
  });
}
