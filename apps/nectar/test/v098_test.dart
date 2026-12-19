// 0.9.8: see which files aren't in Drive yet and why; attach a lost one
// again.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/file_vault.dart';
import 'package:nectar/ui/attachments.dart';

import 'helpers.dart';

void main() {
  testWidgets('a lost copy shows as lost and can be attached again', (
    tester,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('nectar-wait');
    final (state, store) = await startApp(
      tester,
      book: sampleBook(),
      filesDir: tmp,
      size: const Size(390, 844),
    );
    final t = state.book!.txns.first;
    late File local;
    await tester.runAsync(() async {
      final a = await state.files.add('txn:${t.id}', 'receipt.jpg', [1, 2, 3]);
      local = (await state.files.localFile(a))!;
      await local.delete(); // Nectar reinstalled: the copy is gone
    });
    final a = state.book!.attachments.single;
    expect(
      await tester.runAsync(() => state.files.where(a)),
      FileWhere.elsewhere,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FilesSettings(state: state)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 not in Google Drive yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('showWaiting')));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(find.byKey(const Key('waitingFiles')), findsOneWidget);
    expect(find.text('receipt.jpg'), findsOneWidget);
    expect(find.textContaining('this copy was lost'), findsOneWidget);
    expect(find.byKey(Key('reattach-${a.id}')), findsOneWidget);

    // The original, attached again: same place on the entry, here now.
    await tester.runAsync(
      () => state.files.replace(a, 'receipt.jpg', [1, 2, 3, 4]),
    );
    final b = store.book!.attachments.single;
    expect(b.id, a.id);
    expect(b.owner, 'txn:${t.id}');
    expect(b.size, 4);
    expect(await tester.runAsync(() => state.files.where(b)), FileWhere.here);

    // A bill lost for good comes off its entry, so reports stop waiting.
    await tester.runAsync(() async {
      final f = (await state.files.localFile(b))!;
      await f.delete();
    });
    await tester.pumpAndSettle();
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.tap(find.byKey(Key('dropLost-${b.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmDropLost')));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(store.book!.attachments, isEmpty);
    expect(store.book!.txns.any((x) => x.id == t.id), isTrue);
    await tester.runAsync(() => tmp.delete(recursive: true));
  });
}
