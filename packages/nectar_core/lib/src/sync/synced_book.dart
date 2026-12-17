import '../book.dart';
import '../business/codec.dart';
import '../business/model.dart';
import '../codec.dart';
import '../companies.dart';
import '../statement/statement.dart';
import '../ids.dart';
import '../files.dart';
import '../model.dart';
import 'hlc.dart';

/// One change, as it travels between devices: put an entry (or delete it,
/// when [data] is null) under [key], stamped with [hlc].
class Op {
  Op({required this.id, required this.hlc, required this.key, this.data});

  final String id;
  final Hlc hlc;

  /// What changed: `txn:ID`, `account:ID`, `party:ID`, `recurring:ID`,
  /// `category:NAME`, `statement:CARD:DATE`, `actual:ACCOUNT`, `review:ID`
  /// or `meta`.
  final String key;
  final Map<String, Object?>? data;

  Map<String, Object?> toJson() => {
    'id': id,
    'hlc': hlc.toString(),
    'key': key,
    'data': data,
  };

  static Op fromJson(Map<String, Object?> j) => Op(
    id: j['id'] as String,
    hlc: Hlc.parse(j['hlc'] as String),
    key: j['key'] as String,
    data: j['data'] as Map<String, Object?>?,
  );
}

/// Sync bookkeeping kept next to the book on each device.
class SyncState {
  SyncState({
    required this.deviceId,
    Hlc? clock,
    Map<String, Hlc>? stamps,
    List<Op>? outbox,
    this.lastSeq = 0,
    this.serverUrl,
    this.deviceToken,
    this.bookKey,
    this.lastSyncedAt,
  }) : clock = clock ?? Hlc(0, 0, deviceId),
       stamps = stamps ?? {},
       outbox = outbox ?? [];

  final String deviceId;
  Hlc clock;

  /// Latest stamp seen for each key, kept even after a delete so an older
  /// change can't bring the entry back.
  final Map<String, Hlc> stamps;

  /// Changes made here that the server hasn't confirmed yet.
  final List<Op> outbox;

  /// Last server sequence number pulled.
  int lastSeq;

  String? serverUrl;
  String? deviceToken;

  /// The 32-byte encryption key, base64. Never sent to the server.
  String? bookKey;
  DateTime? lastSyncedAt;

  bool get isSetUp =>
      serverUrl != null && deviceToken != null && bookKey != null;

  Map<String, Object?> toJson() => {
    'device': deviceId,
    'clock': clock.toString(),
    'stamps': {for (final e in stamps.entries) e.key: e.value.toString()},
    'outbox': [for (final o in outbox) o.toJson()],
    'lastSeq': lastSeq,
    'server': serverUrl,
    'token': deviceToken,
    'key': bookKey,
    'lastSynced': lastSyncedAt?.toIso8601String(),
  };

  static SyncState fromJson(Map<String, Object?> j) => SyncState(
    deviceId: j['device'] as String,
    clock: Hlc.parse(j['clock'] as String),
    stamps: {
      for (final e in ((j['stamps'] as Map?) ?? {}).entries)
        e.key as String: Hlc.parse(e.value as String),
    },
    outbox: [
      for (final o in (j['outbox'] as List? ?? []))
        Op.fromJson(o as Map<String, Object?>),
    ],
    lastSeq: j['lastSeq'] as int? ?? 0,
    serverUrl: j['server'] as String?,
    deviceToken: j['token'] as String?,
    bookKey: j['key'] as String?,
    lastSyncedAt: j['lastSynced'] == null
        ? null
        : DateTime.parse(j['lastSynced'] as String),
  );

  static SyncState fresh() => SyncState(deviceId: newId().substring(0, 8));
}

/// A book whose every change is recorded as an [Op], so devices can swap
/// changes and end up with the same book. The newest stamp wins per entry.
class SyncedBook {
  SyncedBook(this.book, this.sync, {int Function()? now})
    : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final NectarBook book;
  final SyncState sync;
  final int Function() _now;

  // ----------------------------------------------------- local changes

  void putTxn(Txn t) => _record('txn:${t.id}', txnToJson(t));
  void deleteTxn(String id) => _record('txn:$id', null);
  void putAccount(Account a) => _record('account:${a.id}', accountToJson(a));
  void putParty(Party p) => _record('party:${p.id}', partyToJson(p));
  void putCategory(Category c) =>
      _record('category:${c.name}', {'name': c.name, 'limit': c.monthlyLimit});
  void deleteCategory(String name) => _record('category:$name', null);
  void putRecurring(Recurring r) =>
      _record('recurring:${r.id}', recurringToJson(r));
  void putStatement(CardStatement s) =>
      _record('statement:${s.cardId}:${_d(s.date)}', _statementToJson(s));
  void setActual(String accountId, int amount, DateTime asOf) => _record(
    'actual:$accountId',
    {'account': accountId, 'amount': amount, 'asOf': _d(asOf)},
  );
  void putReview(ReviewItem r) => _record('review:${r.id}', _reviewToJson(r));
  void deleteReview(String id) => _record('review:$id', null);

  void deleteRecurring(String id) => _record('recurring:$id', null);

  /// Says which regular payment an entry counts as ('' = none; null =
  /// let Nectar match it).
  void linkRecurring(String txnId, String? recurringId) =>
      _record('rlink:$txnId', recurringId == null ? null : {'r': recurringId});

  /// Says whether an entry counts in monthly spend (null = Nectar decides).
  void setInSpend(String txnId, bool? counts) =>
      _record('spend:$txnId', counts == null ? null : {'v': counts});

  /// This device's name and Nectar version, so others can see it.
  void putDevice(String id, Map<String, Object?> info) =>
      _record('dev:$id', info);

  /// A file's record (not the file itself).
  void putFile(Attachment a) => _record('file:${a.id}', attachmentToJson(a));
  void deleteFile(String id) => _record('file:$id', null);

  /// Saves a business record (project, vendor, cost line, receipt...).
  void putBiz(Object record) =>
      _record(bizKeyOf(record), bizRecordToJson(record));
  void deleteBiz(Object record) => _record(bizKeyOf(record), null);

  /// Swaps in a whole new business side (after an import). Records no
  /// longer there are deleted on other devices too.
  void replaceBusiness(BusinessBook next) {
    final old = {
      for (final k in bizKinds)
        for (final (key, _) in k.entries(book.business)) key,
    };
    book.business = next;
    final now = <String>{};
    for (final k in bizKinds) {
      for (final (key, data) in k.entries(next)) {
        now.add(key);
        _record(key, data, apply: false);
      }
    }
    for (final key in old.difference(now)) {
      _record(key, null, apply: false);
    }
    _record('bmeta', bizMetaToJson(next), apply: false);
  }

  /// GST-registered companies and expense categories.
  void saveBizSettings() => _record('bmeta', bizMetaToJson(book.business));

  void setMeta({int? monthlyLimit, bool clearLimit = false}) {
    if (clearLimit) {
      book.monthlyLimit = null;
    } else if (monthlyLimit != null) {
      book.monthlyLimit = monthlyLimit;
    }
    _record('meta', _metaJson());
  }

  /// Records the whole book, e.g. after an import or on the first device.
  /// Entries no longer present are deleted on other devices too.
  void recordEverything() {
    final keep = <String>{};
    void put(String key, Map<String, Object?> data) {
      keep.add(key);
      _record(key, data, apply: false);
    }

    put('meta', _metaJson());
    for (final a in book.accounts) {
      put('account:${a.id}', accountToJson(a));
    }
    for (final p in book.parties) {
      put('party:${p.id}', partyToJson(p));
    }
    for (final r in book.recurring) {
      put('recurring:${r.id}', recurringToJson(r));
    }
    for (final c in book.categories) {
      put('category:${c.name}', {'name': c.name, 'limit': c.monthlyLimit});
    }
    for (final t in book.txns) {
      put('txn:${t.id}', txnToJson(t));
    }
    for (final s in book.statements) {
      put('statement:${s.cardId}:${_d(s.date)}', _statementToJson(s));
    }
    for (final a in book.actuals.values) {
      put('actual:${a.accountId}', {
        'account': a.accountId,
        'amount': a.amount,
        'asOf': _d(a.asOf),
      });
    }
    for (final r in book.review) {
      put('review:${r.id}', _reviewToJson(r));
    }
    for (final a in book.attachments) {
      put('file:${a.id}', attachmentToJson(a));
    }
    for (final e in book.recurringLinks.entries) {
      put('rlink:${e.key}', {'r': e.value});
    }
    for (final e in book.spendOverrides.entries) {
      put('spend:${e.key}', {'v': e.value});
    }
    for (final e in book.devices.entries) {
      put('dev:${e.key}', e.value);
    }
    if (!book.business.isEmpty || book.business.gstRegistered.isNotEmpty) {
      put('bmeta', bizMetaToJson(book.business));
    }
    for (final k in bizKinds) {
      for (final (key, data) in k.entries(book.business)) {
        put(key, data);
      }
    }
    // Anything known before but not in the book now is deleted everywhere.
    for (final key in [...sync.stamps.keys]) {
      if (!keep.contains(key)) _record(key, null, apply: false);
    }
  }

  // ---------------------------------------------------- remote changes

  /// Applies changes from other devices. Returns how many changed the book.
  int applyRemote(Iterable<Op> ops) {
    var changed = 0;
    for (final op in ops) {
      sync.clock = sync.clock.receive(op.hlc, _now());
      final current = sync.stamps[op.key];
      if (current != null && !(op.hlc > current)) continue;
      sync.stamps[op.key] = op.hlc;
      _apply(op.key, op.data);
      changed++;
    }
    return changed;
  }

  // ---------------------------------------------------------- internals

  void _record(String key, Map<String, Object?>? data, {bool apply = true}) {
    sync.clock = sync.clock.send(_now());
    final op = Op(id: newId(), hlc: sync.clock, key: key, data: data);
    sync.stamps[key] = op.hlc;
    // A newer change to the same key replaces one still waiting to send.
    sync.outbox.removeWhere((o) => o.key == key);
    sync.outbox.add(op);
    if (apply) _apply(key, data);
  }

  void _apply(String key, Map<String, Object?>? data) {
    final b = book;
    final colon = key.indexOf(':');
    final kind = colon < 0 ? key : key.substring(0, colon);
    final id = colon < 0 ? '' : key.substring(colon + 1);
    void upsert<T>(List<T> list, bool Function(T) same, T? value) {
      final i = list.indexWhere(same);
      if (value == null) {
        if (i >= 0) list.removeAt(i);
      } else if (i >= 0) {
        list[i] = value;
      } else {
        list.add(value);
      }
    }

    switch (kind) {
      case 'txn':
        upsert<Txn>(
          b.txns,
          (t) => t.id == id,
          data == null ? null : txnFromJson(data),
        );
      case 'account':
        upsert<Account>(
          b.accounts,
          (a) => a.id == id,
          data == null ? null : accountFromJson(data),
        );
      case 'party':
        upsert<Party>(
          b.parties,
          (p) => p.id == id,
          data == null ? null : partyFromJson(data),
        );
      case 'recurring':
        upsert<Recurring>(
          b.recurring,
          (r) => r.id == id,
          data == null ? null : recurringFromJson(data),
        );
      case 'category':
        upsert<Category>(
          b.categories,
          (c) => c.name == id,
          data == null
              ? null
              : Category(
                  data['name'] as String,
                  monthlyLimit: data['limit'] as int?,
                ),
        );
      case 'statement':
        final s = data == null ? null : _statementFromJson(data);
        upsert<CardStatement>(
          b.statements,
          (x) => 'statement:${x.cardId}:${_d(x.date)}' == key,
          s,
        );
      case 'actual':
        if (data == null) {
          b.actuals.remove(id);
        } else {
          b.actuals[id] = ActualBalance(
            id,
            data['amount'] as int,
            _pd(data['asOf'] as String),
          );
        }
      case 'review':
        upsert<ReviewItem>(
          b.review,
          (r) => r.id == id,
          data == null ? null : _reviewFromJson(id, data),
        );
      case 'rlink':
        data == null
            ? b.recurringLinks.remove(id)
            : b.recurringLinks[id] = data['r'] as String;
      case 'spend':
        data == null
            ? b.spendOverrides.remove(id)
            : b.spendOverrides[id] = data['v'] as bool;
      case 'dev':
        data == null ? b.devices.remove(id) : b.devices[id] = data;
      case 'file':
        upsert<Attachment>(
          b.attachments,
          (a) => a.id == id,
          data == null ? null : attachmentFromJson(data),
        );
      case 'bmeta':
        if (data != null) applyBizMeta(b.business, data);
      case _ when bizKindFor(kind) != null:
        bizKindFor(kind)!.apply(b.business, id, data);
      case 'meta':
        if (data != null) {
          b.startDate = _pd(data['startDate'] as String);
          b.monthlyLimit = data['monthlyLimit'] as int?;
          b.entities
            ..clear()
            ..addAll((data['entities'] as List).cast<String>());
          b.ownerNames
            ..clear()
            ..addAll([...?(data['ownerNames'] as List?)?.cast<String>()]);
          b.companies = Companies.fromJson(
            (data['companies'] as Map?)?.cast<String, Object?>(),
          );
          b.layouts
            ..clear()
            ..addAll({
              for (final l in (data['layouts'] as List?) ?? const [])
                (l as Map)['signature'] as String: StatementLayout.fromJson(
                  l.cast<String, Object?>(),
                ),
            });
        }
    }
  }

  Map<String, Object?> _metaJson() => {
    'startDate': _d(book.startDate),
    'monthlyLimit': book.monthlyLimit,
    // Copies: applying this map clears and refills the book's own lists.
    'entities': [...book.entities],
    if (!book.companies.isEmpty) 'companies': book.companies.toJson(),
    if (book.layouts.isNotEmpty)
      'layouts': [for (final l in book.layouts.values) l.toJson()],
    if (book.ownerNames.isNotEmpty) 'ownerNames': [...book.ownerNames],
  };

  /// Saves company groups, renames, the company list and statement layouts
  /// (they travel together as the book's settings).
  void saveSettings() => _record('meta', _metaJson());

  static String _d(DateTime d) =>
      dateOnly(d).toIso8601String().substring(0, 10);

  /// "2026-11-13" as a UTC calendar date (DateTime.parse would give local).
  static DateTime _pd(String s) {
    final p = s.split('-').map(int.parse).toList();
    return DateTime.utc(p[0], p[1], p[2]);
  }

  static Map<String, Object?> _statementToJson(CardStatement s) => {
    'card': s.cardId,
    'date': _d(s.date),
    'total': s.total,
    'due': s.dueDate == null ? null : _d(s.dueDate!),
  };

  static CardStatement _statementFromJson(Map<String, Object?> j) =>
      CardStatement(
        cardId: j['card'] as String,
        date: _pd(j['date'] as String),
        total: j['total'] as int,
        dueDate: j['due'] == null ? null : _pd(j['due'] as String),
      );

  // Review items reuse the book codec's shape.
  static Map<String, Object?> _reviewToJson(ReviewItem r) {
    final book = NectarBook(startDate: DateTime.utc(2000))..review.add(r);
    final list = bookToJson(book)['review'] as List;
    return list.single as Map<String, Object?>;
  }

  static ReviewItem _reviewFromJson(String id, Map<String, Object?> j) {
    final book = bookFromJson({
      'startDate': '2000-01-01',
      'review': [
        {...j, 'id': id},
      ],
    });
    return book.review.single;
  }
}
