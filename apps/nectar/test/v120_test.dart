// 1.2: statement passwords remembered per account; tried before asking.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/platform/statement_file.dart';
import 'package:nectar/platform/statement_passwords.dart';
import 'package:nectar/ui/pages/settings_page.dart';
import 'package:pdfrx/pdfrx.dart';

import 'helpers.dart';

// A made-up card statement locked with the password "asha0101".
final locked = File('test/fixtures/locked-card-statement.pdf')
    .readAsBytesSync();

void main() {
  setUp(() => StatementPasswords.memoryForTests = {});
  tearDown(() => StatementPasswords.memoryForTests = null);

  group('opening a locked statement', () {
    setUpAll(() async {
      await pdfrxInitialize(
        tmpPath: Directory.systemTemp.createTempSync('pdfium').path,
      );
      statementPdfIsReady();
    });

    test('a typed password opens it and can be remembered', () async {
      final asked = <bool>[];
      final o = await openWithSavedPasswords(
        'card.pdf',
        locked,
        ask: (retry) async {
          asked.add(retry);
          return asked.length == 1 ? ('wrong', true) : ('asha0101', true);
        },
      );
      expect(asked, [false, true], reason: 'asked again after a wrong one');
      expect(o.typed, 'asha0101');
      expect(o.remember, isTrue);
      expect(o.passwordOf, isNull);
      final st = readStatement(o.source, const {});
      expect(st.isCard, isTrue);
      expect(st.last4, '4321');
      expect(st.totalOut, 170050);
    });

    test('saved passwords are tried first, without asking', () async {
      await StatementPasswords.instance.save('acc-a', 'nope1234');
      await StatementPasswords.instance.save('acc-b', 'asha0101');
      final o = await openWithSavedPasswords(
        'card.pdf',
        locked,
        ask: (_) async => fail('should not ask'),
      );
      expect(o.passwordOf, 'acc-b');
      expect(o.typed, isNull);
    });

    test('with none that works and no one to ask, it stays locked', () async {
      await StatementPasswords.instance.save('acc-a', 'nope1234');
      expect(
        () => openWithSavedPasswords('card.pdf', locked),
        throwsA(isA<WrongPassword>()),
      );
    });

    test('a PDF with no password never touches them', () async {
      await StatementPasswords.instance.save('acc-a', 'nope1234');
      final o = await openWithSavedPasswords(
        'card.pdf',
        File('test/fixtures/card-statement.pdf').readAsBytesSync(),
        ask: (_) async => fail('should not ask'),
      );
      expect(o.passwordOf, isNull);
      expect(o.typed, isNull);
    });
  });

  testWidgets('Settings lists saved passwords by account and forgets them', (
    tester,
  ) async {
    StatementPasswords.memoryForTests = {
      'acc-sbi-octane-cc': 'secret',
      'gone-account': 'old',
    };
    final (state, _) = await startApp(tester, book: sampleBook());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              return TextButton(
                onPressed: () => showStatementPasswords(c, state),
                child: const Text('open'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('SBI Octane CC'), findsOneWidget);
    expect(find.text('An account removed since'), findsOneWidget);
    expect(find.text('secret'), findsNothing, reason: 'never shown');
    await tester.tap(find.byKey(const Key('forgetPassword-acc-sbi-octane-cc')));
    await tester.pumpAndSettle();
    expect(find.text('SBI Octane CC'), findsNothing);
    expect(StatementPasswords.memoryForTests, {'gone-account': 'old'});
  });
}
