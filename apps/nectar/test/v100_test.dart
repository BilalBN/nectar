// 1.0: a new person from the entry form; claim stages; daily backups.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/entry_editor.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

void main() {
  test('a new name in what you typed is offered for the new person', () {
    final b = sampleBook();
    expect(guessPersonName('lent 500 to Ravi Kumar', b), 'Ravi Kumar');
    expect(guessPersonName('lent 500 to ravi from hdfc', b), 'Ravi');
    expect(guessPersonName('lent 500 to Sajan', b), isNull, reason: 'known');
    expect(guessPersonName('paid 500 to my landlord', b), isNull);
    expect(guessPersonName('500 lunch', b), isNull);
  });

  testWidgets('lent to someone new: add them without leaving the entry', (
    tester,
  ) async {
    final (state, store) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    final people = store.book!.parties.length;
    await tester.enterText(
      find.byKey(const Key('quickAdd')),
      'lent 500 to Ravi from hdfc',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    if (find.byKey(const Key('party')).evaluate().isEmpty) {
      await tester.tap(find.text('More details').first);
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.byKey(const Key('party')));
    await tester.tap(find.byKey(const Key('party')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ New person…').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('newPerson')), findsOneWidget);
    expect(find.text('Ravi'), findsWidgets, reason: 'guessed from the text');
    await tester.tap(find.byKey(const Key('addPerson')));
    await tester.pumpAndSettle();
    final b = store.book!;
    expect(b.parties.length, people + 1);
    final ravi = b.parties.firstWhere((p) => p.name == 'Ravi');
    expect(find.text('Ravi'), findsWidgets);
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    final t = store.book!.txns.last;
    expect(t.type, TxnType.lent);
    expect(t.partyId, ravi.id);
    expect(state.ledger.due(ravi.id).net, rupeesToPaise(500));
  });

  testWidgets('claims move To claim → Claimed → Settled, one or many', (
    tester,
  ) async {
    final b = sampleBook();
    final (state, store) = await startApp(tester, book: b);
    final claimable = store.book!.txns
        .where((t) => t.claim.isClaimable)
        .toList();
    expect(claimable, isNotEmpty);
    final t = claimable.first;
    state.go(Section.claims);
    await tester.pumpAndSettle();
    expect(find.textContaining('Settled'), findsWidgets); // the stage tab
    await tester.tap(
      find.byKey(Key('company-${state.book!.companies.groupOf(t.entity!)}')),
    );
    await tester.pumpAndSettle();
    if (t.claim == Claim.claimed) {
      await tester.tap(find.textContaining('Claimed ('));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.byKey(Key('stage-${t.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('stage-${t.id}')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<Claim>, 'Settled'),
    );
    await tester.pumpAndSettle();
    expect(
      store.book!.txns.firstWhere((x) => x.id == t.id).claim,
      Claim.received,
    );
    expect(Claim.received.stage, 'Settled');
    expect(Claim.fromLabel('Settled'), Claim.received);
    // Back again, if it was a mistake.
    await state.setClaimStage([t.id], Claim.toClaim);
    expect(
      store.book!.txns.firstWhere((x) => x.id == t.id).claim,
      Claim.toClaim,
    );
  });

  testWidgets('daily backup: into Drive once a day, the last 30 kept', (
    tester,
  ) async {
    Backup.rounds = 1000;
    final tmp = Directory.systemTemp.createTempSync('nectar-auto');
    final (state, _) = await startApp(
      tester,
      book: sampleBook(),
      filesDir: Directory('${tmp.path}/files'),
    );
    await tester.runAsync(() async {
      final drive = Directory('${tmp.path}/My Drive')..createSync();
      await state.files.setDriveFolder(drive.path);
      final dir = Directory('${drive.path}/Nectar/Backups')
        ..createSync(recursive: true);
      for (var i = 1; i <= 34; i++) {
        File(
          '${dir.path}/nectar-backup-2026-01-${i.toString().padLeft(2, '0')}-0900.nectar',
        ).writeAsStringSync('old');
      }
      File('${dir.path}/my notes.txt').writeAsStringSync('keep me');
      expect(state.autoBackupOn, isFalse);
      await state.setUpAutoBackup('family-pass');
      expect(state.autoBackupOn, isTrue);
      expect(state.autoBackupError, isNull);
      final files = dir.listSync().whereType<File>().toList();
      final backups = files.where((f) => f.path.endsWith('.nectar')).toList();
      expect(backups.length, AppState.keepBackups);
      expect(files.any((f) => f.path.endsWith('my notes.txt')), isTrue);
      final newest = (backups..sort((a, b) => b.path.compareTo(a.path))).first;
      final c = await Backup.open(newest.readAsBytesSync(), 'family-pass');
      expect(c.book.txns.length, state.book!.txns.length);
      // Once a day: nothing more today.
      expect(await state.autoBackupIfDue(), isNull);
      // The password isn't kept, only the key made from it.
      expect(state.pref('autoBackup').toString().contains('family'), isFalse);
      await state.stopAutoBackup();
      expect(state.autoBackupOn, isFalse);
      await tmp.delete(recursive: true);
    });
  });
}
