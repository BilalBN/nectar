// Fixes after 0.8: ⌘L locks from anywhere, Enter saves, and a stuck
// Google Sheets call can't leave Sync loading forever.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:nectar/platform/google_sheets.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/state/sheets_sync.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

Future<void> cmd(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  await tester.pumpAndSettle();
}

/// Sheets that never answer, like a connection that died while the Mac
/// slept.
class _Hangs implements SheetsService {
  @override
  Future<Map<String, TabSnapshot>> read(List<String> tabs) =>
      Completer<Map<String, TabSnapshot>>().future;
  @override
  Future<void> apply(List<SheetOp> ops) => Completer<void>().future;
}

class _NeverAnswers extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      Completer<http.StreamedResponse>().future;
}

const _key =
    '{"type":"service_account","client_email":"nectar@demo.iam.gserviceaccount.com"}';

void main() {
  testWidgets('⌘L locks with nothing focused, and over an open form', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', true);
    state.unlock();
    await tester.pumpAndSettle();
    // Nothing focused: click on empty space first.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await cmd(tester, LogicalKeyboardKey.keyL);
    expect(state.locked, isTrue);

    state.unlock();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add entry'));
    await tester.pumpAndSettle();
    expect(find.text('New entry'), findsOneWidget);
    await cmd(tester, LogicalKeyboardKey.keyL);
    expect(state.locked, isTrue);
    expect(find.text('New entry'), findsNothing, reason: 'the form closed');
  });

  testWidgets('Enter saves the one-line confirm and the full form', (
    tester,
  ) async {
    final (state, store) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    await tester.enterText(
      find.byKey(const Key('quickAdd')),
      'chai 40 on octane',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('“chai 40 on octane”'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('“chai 40 on octane”'), findsNothing);
    expect(store.book!.txns, hasLength(7));
    expect(store.book!.txns.last.amount, rupeesToPaise(40));

    // The full form, with the cursor in the description.
    await tester.enterText(
      find.byKey(const Key('quickAdd')),
      'books 250 on octane',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('moreDetails')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('description')), 'Books');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(store.book!.txns, hasLength(8));
    expect(store.book!.txns.last.description, 'Books');
    // Pressing Enter twice saves once.
    expect(
      store.book!.txns.where((t) => t.description == 'Books'),
      hasLength(1),
    );
  });

  testWidgets('Enter saves an account form', (tester) async {
    final (state, store) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    state.go(Section.accounts);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addAccount')).first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(TextField))
          .first,
      'Kotak 811',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(store.book!.accounts.any((a) => a.name == 'Kotak 811'), isTrue);
  });

  test(
    'a Google call that never answers gives up with a clear message',
    () async {
      GoogleSheets.callTimeout = const Duration(milliseconds: 200);
      addTearDown(() => GoogleSheets.callTimeout = const Duration(seconds: 90));
      final g = GoogleSheets(GoogleSheetsAuth.withClient(_NeverAnswers()), 'x');
      expect(
        g.read(['Log']),
        throwsA(
          isA<SheetsError>().having(
            (e) => e.message,
            'message',
            contains('in time'),
          ),
        ),
      );
    },
  );

  testWidgets('a stuck sync stops, and the next one runs', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    var hang = true;
    final mem = MemorySheets({
      'Log': TabSnapshot('Log', [LogAdapter(state.book!).inputs]),
    });
    state.sheets = SheetsSync(state, service: (_, _) => hang ? _Hangs() : mem);
    await tester.runAsync(() async {
      await state.sheets.setKey(_key);
      await state.sheets.link(
        SheetBook.personal,
        'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit',
      );
    });
    SheetsSync.runLimit = const Duration(milliseconds: 300);
    addTearDown(() => SheetsSync.runLimit = const Duration(minutes: 10));
    await tester.runAsync(() => state.sheets.syncNow());
    expect(state.sheets.running, isFalse);
    expect(state.sheets.error, contains('took too long'));
    hang = false;
    await tester.runAsync(() => state.sheets.syncNow());
    expect(state.sheets.error, isNull);
    expect(state.sheets.lastResult, contains('Personal'));
  });
}
