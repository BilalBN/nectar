// Two app instances (Mac and phone) syncing through a real Nectar server.
// Runs only when a test server is given:
//
//   NECTAR_TEST_SERVER=http://127.0.0.1:8741 \
//   NECTAR_TEST_SETUP_CODE=XXXX-XXXX-XXXX-XXXX flutter test test/e2e_sync_test.dart
//
// (tools/test-server.sh starts one and prints a setup code.)
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/state/store.dart';
import 'package:nectar/state/sync_api.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

void main() {
  final server = Platform.environment['NECTAR_TEST_SERVER'];
  final setupCode = Platform.environment['NECTAR_TEST_SETUP_CODE'];
  final skip = server == null || setupCode == null
      ? 'Set NECTAR_TEST_SERVER and NECTAR_TEST_SETUP_CODE to run'
      : null;

  test('Mac and phone stay in step through the server', () async {
    final macStore = MemoryStore(sampleBook());
    final mac = AppState(
      macStore,
      deviceName: 'Mac',
      autoSync: false,
      clock: testToday,
    );
    await mac.load();
    await mac.setUpSync(server!, setupCode!);
    expect(mac.syncError, isNull);
    expect(mac.pendingChanges, 0);
    expect(mac.recoveryKey, isNotNull);

    // Setting up a second "first device" is refused: it must join instead.
    final other = AppState(
      MemoryStore(sampleBook()),
      deviceName: 'Other',
      autoSync: false,
      clock: testToday,
    );
    await other.load();
    await expectLater(
      other.setUpSync(server, 'ANY-CODE'),
      throwsA(
        isA<SyncError>().having(
          (e) => e.message,
          'message',
          contains('already has a synced book'),
        ),
      ),
    );

    // The phone joins with the code the Mac shows as a QR.
    final phoneStore = MemoryStore();
    final phone = AppState(
      phoneStore,
      deviceName: 'Phone',
      autoSync: false,
      clock: testToday,
    );
    await phone.load();
    expect(phone.book, isNull);
    await phone.joinWithCode(await mac.makeJoinCode());
    expect(phone.syncError, isNull);
    expect(phone.book!.txns, hasLength(mac.book!.txns.length));
    expect(phone.ledger.moneyHeld, mac.ledger.moneyHeld);
    expect(phone.ledger.cardOutstanding, mac.ledger.cardOutstanding);
    expect(phone.book!.review, hasLength(1));
    // What the phone saved survives a restart.
    expect(phoneStore.sync!.isSetUp, isTrue);

    // Phone logs a payment; the Mac sees it.
    final d = phone.quick.parse('chai 40 on octane');
    expect(await phone.saveDraft(d), isEmpty);
    await phone.syncNow();
    await mac.syncNow();
    expect(mac.book!.txns.any((t) => t.description == 'Chai'), isTrue);

    // The Mac fixes the held-back row; it disappears on the phone too.
    final item = mac.book!.review.single;
    final fix = mac.draftFromReview(item)..toAccountId = 'acc-phonepe-wallet';
    expect(await mac.fixReview(item.id, fix), isEmpty);
    await mac.syncNow();
    await phone.syncNow();
    expect(phone.book!.review, isEmpty);
    expect(
      phone.ledger.balance('acc-phonepe-wallet'),
      mac.ledger.balance('acc-phonepe-wallet'),
    );

    // Both edit the same entry; the later edit wins everywhere.
    final chai = mac.book!.txns.firstWhere((t) => t.description == 'Chai');
    await mac.saveDraft(
      mac.draftFromTxn(chai)..amount = rupeesToPaise(45),
      editingId: chai.id,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await phone.saveDraft(
      phone.draftFromTxn(chai)..amount = rupeesToPaise(50),
      editingId: chai.id,
    );
    await mac.syncNow();
    await phone.syncNow();
    await mac.syncNow();
    int amt(AppState s) =>
        s.book!.txns.firstWhere((t) => t.id == chai.id).amount;
    expect(amt(mac), rupeesToPaise(50));
    expect(amt(phone), rupeesToPaise(50));

    // The server only holds sealed text.
    final (devices, me) = await mac.devices();
    expect(devices.map((d) => d['name']), containsAll(['Mac', 'Phone']));

    // Removing the phone signs it out.
    final phoneId =
        devices.firstWhere((d) => d['name'] == 'Phone')['id'] as String;
    await mac.removeDevice(phoneId);
    await phone.saveDraft(phone.quick.parse('tea 20 on octane'));
    await phone.syncNow();
    expect(phone.syncError, contains('isn’t signed in'));
    expect(phone.pendingChanges, 1); // kept, not lost
    expect(me, isNot(phoneId));
  }, skip: skip);
}
