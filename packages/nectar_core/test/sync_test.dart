import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

import 'book_test.dart' show sampleBook;
import 'fixtures.dart';

/// Stands in for the sync server: an append-only list of sealed changes.
class MemoryServer implements SyncTransport {
  final List<SealedOp> log = [];
  int pageSize = 1000;
  int pushes = 0;

  @override
  Future<void> push(List<SealedOp> ops) async {
    pushes++;
    for (final o in ops) {
      if (log.any((x) => x.id == o.id)) continue;
      log.add(SealedOp(id: o.id, blob: o.blob, seq: log.length + 1));
    }
  }

  @override
  Future<PullPage> pull(int sinceSeq) async {
    final rest = log.where((o) => o.seq! > sinceSeq).toList();
    final page = rest.take(pageSize).toList();
    return PullPage(
      page,
      page.isEmpty ? sinceSeq : page.last.seq!,
      more: rest.length > page.length,
    );
  }
}

/// A device: its own book, clock and engine, all talking to one server.
class Device {
  Device(
    String id,
    NectarBook book,
    SyncTransport server,
    String key, {
    required this.clock,
  }) : synced = SyncedBook(book, SyncState(deviceId: id), now: () => clock()) {
    engine = SyncEngine(synced, BookCipher.fromBase64(key), server);
  }

  final SyncedBook synced;
  late final SyncEngine engine;
  int Function() clock;

  NectarBook get book => synced.book;
  Future<SyncReport> sync() => engine.syncOnce();
}

/// Book contents in a fixed order, to compare two devices.
String canonical(NectarBook b) {
  final j = bookToJson(b);
  int byId(Object? a, Object? c) => jsonEncode(a).compareTo(jsonEncode(c));
  for (final k in [
    'accounts',
    'parties',
    'recurring',
    'txns',
    'categories',
    'statements',
    'actuals',
    'review',
  ]) {
    (j[k] as List).sort(byId);
  }
  return jsonEncode(j);
}

void main() {
  final key = BookCipher.newKey();
  var t = 1764000000000;
  int tick() => t += 1000;

  NectarBook emptyBook() => NectarBook(startDate: day(1));

  group('two devices', () {
    test(
      'settings changes keep the company list and reach the other side',
      () async {
        final server = MemoryServer();
        final mac = Device('mac', sampleBook(), server, key, clock: tick);
        final phone = Device('phone', emptyBook(), server, key, clock: tick);
        mac.synced.recordEverything();
        await mac.sync();
        await phone.sync();
        final companies = [...mac.book.entities];
        mac.synced.setMeta(monthlyLimit: 5000000);
        mac.book.companies.groups['Gridnova'] = 'C4B';
        mac.book.companies.renames.add(
          CompanyRename(from: 'C4B', to: 'Gridnova', fromDate: day(20)),
        );
        mac.synced.saveSettings();
        expect(mac.book.entities, companies);
        await mac.sync();
        await phone.sync();
        expect(phone.book.entities, companies);
        expect(phone.book.monthlyLimit, 5000000);
        expect(phone.book.companies.groups, {'Gridnova': 'C4B'});
        expect(phone.book.companies.renames.single.to, 'Gridnova');
      },
    );

    test('a new device receives the whole book', () async {
      final server = MemoryServer();
      final mac = Device('mac', sampleBook(), server, key, clock: tick);
      final phone = Device('phone', emptyBook(), server, key, clock: tick);
      mac.synced.recordEverything();
      await mac.sync();
      final r = await phone.sync();
      expect(r.applied, greaterThan(5));
      expect(canonical(phone.book), canonical(mac.book));
      expect(phone.book.ledger.moneyHeld, mac.book.ledger.moneyHeld);
    });

    test('changes on either side reach the other', () async {
      final server = MemoryServer();
      final mac = Device('mac', sampleBook(), server, key, clock: tick);
      final phone = Device('phone', emptyBook(), server, key, clock: tick);
      mac.synced.recordEverything();
      await mac.sync();
      await phone.sync();

      phone.synced.putTxn(
        txn(TxnType.expense, 450, octane, description: 'Petrol', date: day(26)),
      );
      mac.synced.setActual(hdfcBank.id, rupeesToPaise(9999), day(26));
      await phone.sync();
      await mac.sync();
      await phone.sync();

      expect(mac.book.txns.any((x) => x.description == 'Petrol'), isTrue);
      expect(phone.book.actuals[hdfcBank.id]!.amount, rupeesToPaise(9999));
      expect(canonical(phone.book), canonical(mac.book));
    });

    test('the later edit wins on both, whatever order they sync in', () async {
      final server = MemoryServer();
      final mac = Device('mac', sampleBook(), server, key, clock: tick);
      final phone = Device('phone', emptyBook(), server, key, clock: tick);
      mac.synced.recordEverything();
      await mac.sync();
      await phone.sync();
      final lunch = mac.book.txns.first;

      // Both edit offline; the phone's edit is later.
      mac.synced.putTxn(lunch.copyWith(amount: rupeesToPaise(250)));
      phone.synced.putTxn(lunch.copyWith(amount: rupeesToPaise(260)));
      await phone.sync(); // later edit reaches the server first
      await mac.sync();
      await phone.sync();

      int amount(Device d) =>
          d.book.txns.firstWhere((x) => x.id == lunch.id).amount;
      expect(amount(mac), rupeesToPaise(260));
      expect(amount(phone), rupeesToPaise(260));
    });

    test('a delete stays deleted when an older edit arrives later', () async {
      final server = MemoryServer();
      final mac = Device('mac', sampleBook(), server, key, clock: tick);
      final phone = Device('phone', emptyBook(), server, key, clock: tick);
      mac.synced.recordEverything();
      await mac.sync();
      await phone.sync();
      final lunch = mac.book.txns.first;

      mac.synced.putTxn(lunch.copyWith(amount: rupeesToPaise(1))); // older
      phone.synced.deleteTxn(lunch.id); // newer
      await phone.sync();
      await mac.sync();
      await phone.sync();

      expect(mac.book.txns.any((x) => x.id == lunch.id), isFalse);
      expect(phone.book.txns.any((x) => x.id == lunch.id), isFalse);
    });

    test(
      'a device whose clock runs behind still wins with a later edit',
      () async {
        final server = MemoryServer();
        var macTime = 2000000000000; // far ahead
        final mac = Device(
          'mac',
          sampleBook(),
          server,
          key,
          clock: () => macTime += 1000,
        );
        final phone = Device('phone', emptyBook(), server, key, clock: tick);
        mac.synced.recordEverything();
        await mac.sync();
        await phone.sync(); // phone's clock moves past the Mac's stamps

        final lunch = phone.book.txns.first;
        phone.synced.putTxn(lunch.copyWith(description: 'Edited on phone'));
        await phone.sync();
        await mac.sync();
        expect(
          mac.book.txns.firstWhere((x) => x.id == lunch.id).description,
          'Edited on phone',
        );
      },
    );

    test('a re-import deletes entries that are gone from the sheet', () async {
      final server = MemoryServer();
      final mac = Device('mac', sampleBook(), server, key, clock: tick);
      final phone = Device('phone', emptyBook(), server, key, clock: tick);
      mac.synced.recordEverything();
      await mac.sync();
      await phone.sync();

      final gone = mac.book.txns.first.id;
      mac.book.txns.removeWhere((x) => x.id == gone);
      mac.synced.recordEverything();
      await mac.sync();
      await phone.sync();
      expect(phone.book.txns.any((x) => x.id == gone), isFalse);
      expect(canonical(phone.book), canonical(mac.book));
    });

    test('meta, statements, reviews and accounts all travel', () async {
      final server = MemoryServer();
      final mac = Device('mac', sampleBook(), server, key, clock: tick);
      final phone = Device('phone', emptyBook(), server, key, clock: tick);
      mac.synced.recordEverything();
      await mac.sync();
      await phone.sync();

      mac.synced
        ..setMeta(monthlyLimit: rupeesToPaise(70000))
        ..putStatement(
          CardStatement(
            cardId: hdfcCard.id,
            date: day(13),
            total: rupeesToPaise(2240),
          ),
        )
        ..putAccount(hdfcBank.copyWith(aliases: ['HDFC Savings']))
        ..putReview(
          ReviewItem(
            id: 'r1',
            raw: RawEntry(type: 'Lent', amount: 5, ref: 'Log!7'),
            issues: [const Issue('party', 'Lent needs a person or party')],
          ),
        );
      await mac.sync();
      await phone.sync();
      expect(phone.book.monthlyLimit, rupeesToPaise(70000));
      expect(
        phone.book.latestStatement(hdfcCard.id)!.total,
        rupeesToPaise(2240),
      );
      expect(phone.book.account(hdfcBank.id)!.aliases, ['HDFC Savings']);
      expect(phone.book.review.single.issues.single.field, 'party');

      phone.synced.deleteReview('r1');
      await phone.sync();
      await mac.sync();
      expect(mac.book.review, isEmpty);
    });

    test('large first uploads go in batches and pull in pages', () async {
      final server = MemoryServer()..pageSize = 50;
      final b = sampleBook();
      for (var i = 0; i < 450; i++) {
        b.txns.add(txn(TxnType.expense, i + 1, hdfcBank, description: 'n$i'));
      }
      final mac = Device('mac', b, server, key, clock: tick);
      final phone = Device('phone', emptyBook(), server, key, clock: tick);
      mac.synced.recordEverything();
      await mac.sync();
      expect(server.pushes, 3);
      await phone.sync();
      expect(phone.book.txns, hasLength(b.txns.length));
    });
  });

  group('offline', () {
    test('changes wait in the outbox and survive a restart', () async {
      final mac = SyncedBook(
        sampleBook(),
        SyncState(deviceId: 'mac'),
        now: tick,
      );
      mac.putTxn(txn(TxnType.expense, 10, hdfcBank, description: 'offline'));
      mac.putTxn(mac.book.txns.last.copyWith(amount: rupeesToPaise(20)));
      // Two edits to one entry leave one change waiting.
      expect(mac.sync.outbox, hasLength(1));

      final restored = SyncState.fromJson(
        jsonDecode(jsonEncode(mac.sync.toJson())) as Map<String, Object?>,
      );
      expect(restored.outbox.single.data!['amount'], rupeesToPaise(20));
      expect(restored.stamps.keys, mac.sync.stamps.keys);
      expect(restored.clock, mac.sync.clock);
    });

    test('a failed push keeps the changes for next time', () async {
      final mac = Device('mac', sampleBook(), _Broken(), key, clock: tick);
      mac.synced.putTxn(txn(TxnType.expense, 10, hdfcBank));
      await expectLater(mac.sync(), throwsA(isA<StateError>()));
      expect(mac.synced.sync.outbox, hasLength(1));
    });
  });

  group('encryption', () {
    test('the server only sees sealed text', () async {
      final server = MemoryServer();
      final mac = Device('mac', sampleBook(), server, key, clock: tick);
      mac.synced.recordEverything();
      await mac.sync();
      final all = server.log.map((o) => o.blob).join();
      expect(all, isNot(contains('HDFC')));
      expect(all, isNot(contains('Lunch')));
    });

    test('a different key cannot read, and tampering is caught', () async {
      final a = BookCipher.fromBase64(key);
      final b = BookCipher.fromBase64(BookCipher.newKey());
      final sealed = await a.seal('hello');
      expect(await a.open(sealed), 'hello');
      await expectLater(
        b.open(sealed),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      final bytes = base64Decode(sealed)..[20] ^= 1;
      await expectLater(
        a.open(base64Encode(bytes)),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });

    test('join codes and recovery keys round-trip', () {
      final code = JoinCode(
        server: 'https://nectar.gridnovatech.in',
        invite: 'abc123',
        bookKey: key,
      );
      final back = JoinCode.parse(' ${code.toString()} \n');
      expect(back.server, code.server);
      expect(back.invite, 'abc123');
      expect(back.bookKey, key);
      expect(() => JoinCode.parse('hello'), throwsFormatException);

      final rec = recoveryKeyText(key);
      expect(rec.split('-'), hasLength(16));
      expect(bookKeyFromRecovery(rec.toLowerCase()), key);
      expect(() => bookKeyFromRecovery('1234'), throwsFormatException);
    });
  });

  group('clock', () {
    test('stamps order by time, then counter, then device', () {
      const a = Hlc(1000, 0, 'mac');
      final b = a.send(1000);
      expect(b > a, isTrue);
      expect(b.counter, 1);
      final c = const Hlc(500, 0, 'phone').receive(b, 400);
      expect(c > b, isTrue);
      expect(Hlc.parse(c.toString()), c);
      expect(c.toString().compareTo(b.toString()), greaterThan(0));
    });
  });
}

class _Broken implements SyncTransport {
  @override
  Future<void> push(List<SealedOp> ops) async => throw StateError('offline');
  @override
  Future<PullPage> pull(int sinceSeq) async => throw StateError('offline');
}
