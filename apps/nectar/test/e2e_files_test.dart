// Bills relayed between a phone and a Mac through a real Nectar server.
// Runs only when a test server is given (see e2e_sync_test.dart):
//
//   NECTAR_TEST_SERVER=http://127.0.0.1:8741 \
//   NECTAR_TEST_SETUP_CODE=XXXX-XXXX-XXXX-XXXX \
//   flutter test test/e2e_files_test.dart
import 'dart:io';
import 'dart:math';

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

  test(
    'a phone bill goes to the Mac\'s Drive and leaves the server',
    () async {
      final tmp = await Directory.systemTemp.createTemp('nectar-files');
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

      // A 3 MB "photo" of a bill: random, so it can't shrink, and over one
      // upload part... plus a text bill that does shrink.
      final r = Random(3);
      final photo = List.generate(9 * 1024 * 1024, (_) => r.nextInt(256));
      final t = phone.book!.txns.first;
      final a = await phone.files.add('txn:${t.id}', 'IMG_2041.jpg', photo);
      final csv = List.generate(200000, (i) => 'a,b,c\n'.codeUnitAt(i % 6));
      final b = await phone.files.add('txn:${t.id}', 'bill.csv', csv);
      await phone.files.process();
      expect(phone.book!.file(a.id)!.onServer, isTrue);
      expect(phone.book!.file(b.id)!.packedSize, lessThan(csv.length ~/ 20));
      final api = phone.fileApi!;
      expect(await api.getFile(a.id), isNotNull);
      await phone.syncNow();

      await mac.syncNow();
      await mac.files.process();
      final got = mac.book!.file(a.id)!;
      expect(got.inDrive, isTrue);
      expect(got.onServer, isFalse);
      final saved = File('${drive.path}/Nectar/${got.drivePath}');
      expect(await saved.readAsBytes(), photo);
      expect(got.drivePath, startsWith('Personal/'));
      expect(await api.getFile(a.id), isNull, reason: 'gone from the server');
      expect(await mac.files.localFile(got), isNull, reason: 'no extra copy');

      // A bill added on the Mac goes straight to Drive; the phone asks for it.
      final pdf = [...csv, ...'%PDF end'.codeUnits];
      final c = await mac.files.add('txn:${t.id}', 'INV-9.pdf', pdf);
      await mac.files.process();
      expect(mac.book!.file(c.id)!.inDrive, isTrue);
      expect(mac.book!.file(c.id)!.onServer, isFalse);
      await mac.syncNow();
      await phone.syncNow();
      final want = phone.book!.file(c.id)!;
      expect(await phone.files.localFile(want), isNull);
      await phone.files.request(want);
      await phone.syncNow();
      await mac.syncNow();
      await mac.files.process();
      expect(mac.book!.file(c.id)!.onServer, isTrue);
      await mac.syncNow();
      await phone.syncNow();
      await phone.files.process();
      final here = await phone.files.localFile(phone.book!.file(c.id)!);
      expect(await here!.readAsBytes(), pdf);
      expect(phone.book!.file(c.id)!.wantedBy, isNull);
      expect(await api.getFile(c.id), isNull);
      expect(
        (await SyncApi(
          server,
          token: phone.syncState!.deviceToken,
        ).getFile(b.id)),
        isNull,
      );
      // Each device tells the others its version.
      expect(phone.book!.devices[mac.syncState!.deviceId]!['name'], 'Mac');
      expect(phone.book!.devices[mac.syncState!.deviceId]!['version'], 'dev');
      await tmp.delete(recursive: true);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
