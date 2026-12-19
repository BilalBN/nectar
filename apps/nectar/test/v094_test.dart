// 0.9.4: a claims report waits until every bill is here.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/platform/claim_bills.dart';
import 'package:nectar/ui/gather_bills.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

void main() {
  testWidgets('waits for a missing bill, then carries on', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('nectar-gather');
    final (state, _) = await startApp(
      tester,
      book: sampleBook(),
      filesDir: tmp,
    );
    final t = state.book!.txns.first;
    final groups = [
      CompanyClaims('C4B', [ClaimEntry(t, 'Antcep')]),
    ];
    late File local;
    await tester.runAsync(() async {
      final a = await state.files.add('txn:${t.id}', 'bill.jpg', [1, 2, 3]);
      local = (await state.files.localFile(a))!;
      await local.rename('${local.path}.away');
    });
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => result = await gatherBills(c, state, groups),
            child: const Text('Report'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Report'));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(find.byKey(const Key('gatherBills')), findsOneWidget);
    expect(find.text('Getting 1 bill'), findsOneWidget);
    expect(find.textContaining('sync isn\'t set up'), findsOneWidget);

    // It turns up: the next round sees it and the report goes ahead.
    await tester.runAsync(() => File('${local.path}.away').rename(local.path));
    for (var i = 0; i < 20 && result == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gatherBills')), findsNothing);
    expect(result, isTrue);
    await tester.runAsync(() => tmp.delete(recursive: true));
  });

  test('a photo this library can\'t read asks the device', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // No device here: no answer, and the report says it couldn't be read.
    expect(await nativeJpeg(Uint8List.fromList([0, 1, 2]), hq: false), isNull);
  });
}
