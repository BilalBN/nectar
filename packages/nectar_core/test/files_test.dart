import 'dart:math';
import 'dart:typed_data';

import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

void main() {
  test('packing is lossless and only kept when it saves space', () {
    final text = Uint8List.fromList(
      List.generate(
        200000,
        (i) => 'Invoice line $i, GST 18%\n'.codeUnitAt(i % 24),
      ),
    );
    final p = packLossless(text);
    expect(p.packing, isNot(Packing.none));
    expect(p.bytes.length, lessThan(text.length ~/ 10));
    expect(unpackFile(p.bytes, p.packing), text);

    // Random bytes (like a JPEG's insides) don't shrink: kept as they are.
    final r = Random(1);
    final noise = Uint8List.fromList(
      List.generate(100000, (_) => r.nextInt(256)),
    );
    final q = packLossless(noise);
    expect(q.packing, Packing.none);
    expect(unpackFile(q.bytes, q.packing), noise);
  });

  test('a sealed file opens only with the same key', () async {
    final c = BookCipher.fromBase64(BookCipher.newKey());
    final data = List.generate(5000, (i) => i % 256);
    final sealed = await c.sealBytes(data);
    expect(sealed, isNot(data));
    expect(await c.openBytes(sealed), data);
    final other = BookCipher.fromBase64(BookCipher.newKey());
    expect(other.openBytes(sealed), throwsA(anything));
  });

  test('file records sync like everything else, and get Drive names', () async {
    final book = NectarBook(startDate: DateTime.utc(2026, 10));
    book.txns.add(
      Txn(
        id: 't1',
        date: DateTime.utc(2026, 11, 2),
        type: TxnType.expense,
        amount: rupeesToPaise(1299),
        accountId: 'a',
        description: 'Amazon order',
      ),
    );
    final a = Attachment(
      id: 'f1',
      owner: 'txn:t1',
      name: 'IMG_2041.jpg',
      size: 2048,
      sha256: await sha256Hex([1, 2, 3]),
      added: DateTime.utc(2026, 11, 3),
    );
    final here = SyncedBook(book, SyncState.fresh());
    here.putFile(a);
    expect(book.filesFor('txn:t1').single.id, 'f1');

    final other = NectarBook(startDate: DateTime.utc(2026, 10));
    SyncedBook(other, SyncState.fresh()).applyRemote(here.sync.outbox);
    expect(other.file('f1')!.name, 'IMG_2041.jpg');

    // Round trip through the saved book.
    final back = bookFromJson(bookToJson(book));
    expect(back.file('f1')!.owner, 'txn:t1');

    expect(
      drivePathFor(book, a),
      'Personal/2026-11/2026-11-02 Amazon order Rs 1,299.jpg',
    );
    final moved = a.copyWith(drivePath: 'x', onServer: true, wantedBy: 'd2');
    expect(moved.inDrive, isTrue);
    expect(moved.copyWith(clearWanted: true).wantedBy, isNull);
  });

  test('a business document gets a business name', () {
    final book = NectarBook(startDate: DateTime.utc(2026, 10));
    book.business = BusinessBook(
      vendors: [Vendor(id: 'v', name: 'Manbal.ai')],
      projects: [Project(id: 'p', code: 'HX-1', name: 'Museum')],
      documents: [
        BizDocument(
          id: 'd',
          projectId: 'p',
          type: DocType.vendorInvoice,
          number: 'INV-123',
          vendorId: 'v',
          date: DateTime.utc(2026, 10, 5),
          amount: rupeesToPaise(30240),
        ),
      ],
    );
    final a = Attachment(
      id: 'f',
      owner: ownerKeyFor('bdoc', 'd'),
      name: 'invoice.pdf',
      size: 1,
      sha256: '00',
      added: DateTime.utc(2026, 10, 6),
    );
    expect(
      drivePathFor(book, a),
      'Business/2026-10/2026-10-05 HX-1 Manbal.ai Vendor invoice INV-123 '
      'Rs 30,240 invoice.pdf',
    );
    expect(ownerKeyFor('bpay', 'txn:t9'), 'txn:t9');
  });

  test('devices tell each other their version; a draft keeps its id', () {
    final book = NectarBook(startDate: DateTime.utc(2026, 10));
    final here = SyncedBook(book, SyncState.fresh());
    here.putDevice('mac', {'name': 'Mac', 'version': '0.8.2 (build 14)'});
    final other = NectarBook(startDate: DateTime.utc(2026, 10));
    SyncedBook(other, SyncState.fresh()).applyRemote(here.sync.outbox);
    expect(other.devices['mac']!['version'], '0.8.2 (build 14)');
    expect(bookFromJson(bookToJson(book)).devices['mac']!['name'], 'Mac');

    book.accounts.add(Account(id: 'a', name: 'HDFC', kind: AccountKind.bank));
    final d = Draft(text: '', date: DateTime.utc(2026, 12, 1))
      ..amount = rupeesToPaise(100)
      ..accountId = 'a'
      ..category = 'Food and Dining'
      ..id = 'fixed-id';
    final (t, issues) = book.entryFromDraft(d);
    expect(issues, isEmpty);
    expect(t!.id, 'fixed-id');
  });
}
