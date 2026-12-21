import 'dart:convert';

import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

void main() {
  Backup.rounds = 1000;
  NectarBook book() {
    final b = NectarBook(
      startDate: DateTime.utc(2026, 10),
      accounts: [Account(id: 'hdfc', name: 'HDFC', kind: AccountKind.bank)],
    );
    b.txns.add(
      Txn(
        id: 't1',
        date: DateTime.utc(2026, 11, 2),
        type: TxnType.expense,
        amount: rupeesToPaise(250),
        accountId: 'hdfc',
        description: 'Lunch',
        business: const BizTag(kind: BizTagKind.expense, projectId: 'p'),
      ),
    );
    b.business.projects.add(Project(id: 'p', code: 'P-1', name: 'Kiosk'));
    b.business.tdsDeposited.add('2026-10');
    return b;
  }

  test('seal and open with the password', () async {
    final bytes = await Backup.seal(
      book(),
      'secret123',
      now: DateTime.utc(2026, 12, 11, 4),
      device: 'Mac',
    );
    // Readable on the outside, sealed inside.
    final text = utf8.decode(bytes);
    expect(text, contains('nectar-backup'));
    expect(text, isNot(contains('Lunch')));
    expect(Backup.peek(bytes).device, 'Mac');

    final c = await Backup.open(bytes, 'secret123');
    expect(c.entries, 1);
    expect(c.projects, 1);
    expect(c.book.txns.single.business!.projectId, 'p');
    expect(c.book.business.tdsDeposited, {'2026-10'});
    expect(c.lastEntry, DateTime.utc(2026, 11, 2));
  });

  test('a wrong password or a changed file is refused', () async {
    final bytes = await Backup.seal(book(), 'secret123');
    expect(
      () => Backup.open(bytes, 'nope-nope'),
      throwsA(isA<BackupPasswordError>()),
    );
    expect(() => Backup.peek(utf8.encode('{}')), throwsFormatException);
  });

  test('short passwords are refused', () {
    expect(() => Backup.seal(book(), '123'), throwsArgumentError);
  });

  test(
    'daily backups: sealed with a saved key, opened with the password',
    () async {
      final k = await Backup.keyFor('pass-word');
      final back = BackupKey.fromJson(k.toJson())!;
      final bytes = await Backup.sealWith(book(), back, device: 'Mac');
      final c = await Backup.open(bytes, 'pass-word');
      expect(c.book.txns.length, book().txns.length);
      expect(c.info.device, 'Mac');
      expect(
        () => Backup.open(bytes, 'other-pass'),
        throwsA(isA<BackupPasswordError>()),
      );
      expect(BackupKey.fromJson('nonsense'), isNull);
    },
  );
}
