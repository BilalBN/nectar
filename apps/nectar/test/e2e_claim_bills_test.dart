// A claims report on the Mac waits for a bill still on the phone, then
// has it. Runs only when a test server is given (see e2e_sync_test.dart).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nectar/platform/claim_bills.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/state/store.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

void main() {
  final server = Platform.environment['NECTAR_TEST_SERVER'];
  final setupCode = Platform.environment['NECTAR_TEST_SETUP_CODE'];
  final skip = server == null || setupCode == null
      ? 'Set NECTAR_TEST_SERVER and NECTAR_TEST_SETUP_CODE to run'
      : null;

  test(
    'the report gets every bill, from wherever it is',
    () async {
      final tmp = await Directory.systemTemp.createTemp('nectar-claims');
      final drive = Directory('${tmp.path}/My Drive')..createSync();
      AppState app(String name, MemoryStore s) => AppState(
        s,
        deviceName: name,
        autoSync: false,
        clock: testToday,
        filesDir: Directory('${tmp.path}/$name'),
      );
      final mac = app('Mac', MemoryStore(sampleBook()));
      await mac.load();
      await mac.setUpSync(server!, setupCode!);
      await mac.files.setDriveFolder(drive.path);
      final phone = app('Phone', MemoryStore());
      await phone.load();
      await phone.joinWithCode(await mac.makeJoinCode());

      // Attached on the phone; the phone hasn't sent it yet.
      final t = phone.book!.txns.first;
      final a = await phone.files.add('txn:${t.id}', 'receipt.jpg', [1, 2, 3]);
      await phone.syncNow();
      await mac.syncNow();
      expect(await mac.files.openable(mac.book!.file(a.id)!), isNull);
      var left = await fetchBills(mac, [a.id]);
      expect(left.single.id, a.id);
      expect(billWait(mac, left.single), contains('phone'));

      // The phone opens and sends it: the Mac's next round has it.
      await phone.files.process();
      await phone.syncNow();
      left = await fetchBills(mac, [a.id]);
      expect(left, isEmpty);
      expect(mac.book!.file(a.id)!.inDrive, isTrue);

      // The other way: the phone makes a report with a bill only in Drive.
      final b = await mac.files.add('txn:${t.id}', 'INV-1.pdf', [9, 8, 7]);
      await mac.files.process();
      await mac.syncNow();
      await phone.syncNow();
      left = await fetchBills(phone, [b.id]);
      expect(billWait(phone, left.single), contains('Mac'));
      await mac.syncNow();
      await mac.files.process();
      await mac.syncNow();
      left = await fetchBills(phone, [b.id]);
      expect(left, isEmpty);
      await tmp.delete(recursive: true);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
