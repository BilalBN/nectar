// Keeping your two Google Sheets in step with Nectar, from the Mac.
//
// The key, the sheet links and what each tab looked like at the last sync
// stay on this device (they aren't part of your book). Sheet changes wait
// in [incoming] until you approve them.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' hide Category;
import 'package:nectar_core/nectar_core.dart';

import '../platform/google_drive.dart';
import '../platform/google_sheets.dart';
import '../platform/problem_log.dart';
import 'app_state.dart';

enum SheetBook { personal, tracker }

/// A sheet change, and which spreadsheet it came from.
class Incoming {
  Incoming(this.book, this.change);
  final SheetBook book;
  final SheetChange change;
  String get key => '${book.name}|${change.key}';
}

class SheetsSync extends ChangeNotifier {
  SheetsSync(this.app, {this.service, this.findLink});
  final AppState app;

  /// Tests pass memory sheets; the app talks to Google.
  final SheetsService Function(SheetBook which, String id)? service;

  /// Tests: finds a bill's Drive link by its path in the Nectar folder.
  final Future<String?> Function(String path)? findLink;
  GoogleDriveLinks? _drive;

  /// Drive links found for bills: attachment id -> link.
  Map<String, String> get billLinks =>
      ((_cfg['billLinks'] as Map?) ?? const {}).cast<String, String>();

  /// Why bill links can't be found right now (null: they can).
  String? get billLinksProblem => _cfg['billLinksProblem'] as String?;

  /// Looks up links for bills saved in Drive that don't have one yet, a
  /// few dozen per sync. Each is looked up once.
  Future<void> _findBillLinks() async {
    final book = app.book!;
    final known = billLinks;
    final todo = [
      for (final a in book.attachments)
        if (a.owner.startsWith('txn:') &&
            a.drivePath != null &&
            !known.containsKey(a.id))
          a,
    ].take(40).toList();
    if (todo.isEmpty) {
      if (billLinksProblem != null) {
        await _save({..._cfg, 'billLinksProblem': null});
      }
      return;
    }
    final found = {...known};
    String? problem;
    try {
      final find =
          findLink ?? (_drive ??= GoogleDriveLinks(_googleAuth())).linkFor;
      for (final a in todo) {
        final link = await find(a.drivePath!);
        if (link != null) found[a.id] = link;
      }
    } on DriveError catch (e) {
      problem = e.message;
    } on SheetsError catch (e) {
      problem = e.message;
    }
    await _save({..._cfg, 'billLinks': found, 'billLinksProblem': problem});
  }

  /// The Bill column for an entry: a link to its bill (the first, if it has
  /// several), or the file names until Drive has them.
  Object? _billCell(Txn t) {
    final files = app.book!.filesFor('txn:${t.id}');
    if (files.isEmpty) return null;
    final links = billLinks;
    final more = files.length > 1 ? ' +${files.length - 1} more' : '';
    final first = files.firstWhere(
      (a) => links.containsKey(a.id),
      orElse: () => files.first,
    );
    final link = links[first.id];
    if (link == null) return files.map((a) => a.name).join(', ');
    String q(String x) => x.replaceAll('"', '""');
    return '=HYPERLINK("${q(link)}","${q(first.name)}$more")';
  }

  GoogleSheetsAuth? _auth;
  Timer? _timer;

  Map<String, Object?> get _cfg =>
      (app.pref('sheets') as Map?)?.cast<String, Object?>() ?? {};

  Future<void> _save(Map<String, Object?> cfg) => app.setPref('sheets', cfg);

  /// Sync runs on the Mac (and in tests).
  bool get supported => service != null || Platform.isMacOS;

  String? get keyJson => _cfg['key'] as String?;
  String? get email => keyJson == null ? null : serviceAccountEmail(keyJson!);
  String? id(SheetBook b) => _cfg[b.name] as String?;
  String? title(SheetBook b) => _cfg['${b.name}Title'] as String?;
  bool get ready =>
      email != null &&
      (id(SheetBook.personal) ?? id(SheetBook.tracker)) != null;
  bool get auto => _cfg['auto'] as bool? ?? true;
  DateTime? get lastRun {
    final v = _cfg['lastRun'] as String?;
    return v == null ? null : DateTime.tryParse(v);
  }

  String? get lastResult => _cfg['lastResult'] as String?;
  String? error;
  bool running = false;
  List<Incoming> incoming = [];

  Map<String, TabState> _states(SheetBook b) {
    final all = (_cfg['state'] as Map?)?[b.name] as Map?;
    return {
      for (final e in (all ?? const {}).entries)
        e.key as String: TabState.fromJson(
          (e.value as Map).cast<String, Object?>(),
        ),
    };
  }

  Future<void> _setStates(SheetBook b, Map<String, TabState> s) async {
    final cfg = {..._cfg};
    final all = {...?(cfg['state'] as Map?)?.cast<String, Object?>()};
    all[b.name] = {for (final e in s.entries) e.key: e.value.toJson()};
    cfg['state'] = all;
    await _save(cfg);
  }

  /// Returns the email to share with, or null if it isn't a key file.
  Future<String?> setKey(String json) async {
    final mail = serviceAccountEmail(json);
    if (mail == null) return null;
    _auth?.close();
    _auth = null;
    await _save({..._cfg, 'key': json});
    notifyListeners();
    return mail;
  }

  /// Links a sheet and checks Nectar can read it. Returns its title.
  Future<String> link(SheetBook b, String link) async {
    final sid = sheetIdFrom(link);
    if (sid == null) {
      throw SheetsError('That doesn\'t look like a Google Sheets link.');
    }
    final need = b == SheetBook.personal
        ? [LogAdapter(app.book!).tab]
        : [for (final a in TrackerContext(app.book!).adapters()) a.tab];
    var title = '';
    if (service == null) {
      final g = GoogleSheets(_googleAuth(), sid);
      final (t, tabs) = await g.describe();
      title = t;
      final missing = need.where((n) => !tabs.contains(n)).toList();
      if (missing.isNotEmpty) {
        throw SheetsError(
          '"$t" has no ${missing.map((m) => '"$m"').join(', ')} tab. '
          'Is it the ${b == SheetBook.personal ? 'Personal Finance' : 'Business Project Tracker'} sheet?',
        );
      }
    }
    final cfg = {..._cfg, b.name: sid, '${b.name}Title': title};
    // A different sheet starts fresh.
    final st = {...?(cfg['state'] as Map?)?.cast<String, Object?>()}
      ..remove(b.name);
    cfg['state'] = st;
    await _save(cfg);
    notifyListeners();
    return title;
  }

  Future<void> unlink(SheetBook b) async {
    final cfg = {..._cfg}
      ..remove(b.name)
      ..remove('${b.name}Title');
    await _save(cfg);
    incoming.removeWhere((i) => i.book == b);
    notifyListeners();
  }

  Future<void> setAuto(bool on) async {
    await _save({..._cfg, 'auto': on});
    start();
    notifyListeners();
  }

  GoogleSheetsAuth _googleAuth() {
    final k = keyJson;
    if (k == null) throw SheetsError('Add the Google key first.');
    return _auth ??= GoogleSheetsAuth(k);
  }

  SheetsService _service(SheetBook b, String sid) =>
      service?.call(b, sid) ?? GoogleSheets(_googleAuth(), sid);

  List<TabAdapter> _adapters(SheetBook b) => b == SheetBook.personal
      ? [
          LogAdapter(app.book!, bill: _billCell),
          // The Plan tab, if the sheet has one.
          LimitsAdapter(app.book!),
          RecurringAdapter(app.book!),
        ]
      : TrackerContext(app.book!).adapters();

  /// Every 5 minutes while the app is open.
  void start() {
    _timer?.cancel();
    if (!app.autoSync || !supported || !auto) return;
    _timer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (ready && !running) unawaited(syncNow());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _auth?.close();
    super.dispose();
  }

  /// The longest a whole sync may take. Each call to Google has its own
  /// limit too; this is the backstop, so "Syncing" can never stick.
  static Duration runLimit = const Duration(minutes: 10);
  int _generation = 0;

  /// Syncs both sheets. Changes from the sheets wait in [incoming].
  Future<void> syncNow() async {
    if (running || app.book == null) return;
    running = true;
    error = null;
    notifyListeners();
    final gen = ++_generation;
    try {
      await _run(gen).timeout(runLimit);
    } on TimeoutException {
      if (gen == _generation) {
        _auth?.close();
        error =
            'Sync with Google Sheets took too long and was stopped. Nectar '
            'tries again in a few minutes.';
      }
    } on SheetsError catch (e) {
      error = e.message;
    } on FormatException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Sync with Google Sheets failed: $e';
    } finally {
      if (error != null) ProblemLog.instance.note('Google Sheets', error!);
      if (gen == _generation) {
        // A run that was stopped can't finish later and overwrite a newer one.
        _generation++;
        running = false;
        notifyListeners();
      }
    }
  }

  Future<void> _run(int gen) async {
    final found = <Incoming>[];
    final parts = <String>[];
    for (final b in SheetBook.values) {
      final sid = id(b);
      if (sid == null) continue;
      if (b == SheetBook.personal) await _findBillLinks();
      final run = await syncSheet(_service(b, sid), _adapters(b), _states(b));
      if (gen != _generation) return;
      await _setStates(b, run.states);
      found.addAll([for (final c in run.incoming) Incoming(b, c)]);
      final n = run.written + run.added + run.removed;
      parts.add(
        '${b == SheetBook.personal ? 'Personal' : 'Tracker'}: '
        '${n == 0 ? 'up to date' : '$n ${n == 1 ? 'change' : 'changes'} sent'}',
      );
    }
    if (gen != _generation) return;
    incoming = found;
    await _save({
      ..._cfg,
      'lastRun': DateTime.now().toUtc().toIso8601String(),
      'lastResult': parts.join(' · '),
    });
  }

  Future<void> _resolved(Incoming i) async {
    incoming.removeWhere((x) => x.key == i.key);
    notifyListeners();
    // Write back straight away, so the sheet shows the decision.
    unawaited(syncNow());
  }

  /// Takes the sheet's version into Nectar.
  Future<void> approve(Incoming i) async {
    final c = i.change;
    if (c.kind == ChangeKind.removed) {
      final r = c.nectarRecord;
      if (r is Txn) {
        await app.deleteTxn(r.id);
      } else if (r is Recurring) {
        await app.deleteRecurring(r.id);
      } else if (r is Category) {
        // The limit row went: the category stays, without a limit.
        await app.setCategoryLimit(r.name, null);
      } else if (r != null) {
        // A tracker row you deleted: a ledger entry stays as a personal one.
        await app.deleteBiz(r);
      }
    } else {
      final r = c.parsed?.record;
      if (r == null || !(c.parsed?.ok ?? false)) return;
      if (r is Txn) {
        await app.putSheetTxn(r);
      } else if (r is Recurring) {
        await app.saveRecurring(r);
      } else if (r is Category) {
        await app.setCategoryLimit(r.name, r.monthlyLimit);
      } else if (r is FixedValue) {
        if (r.label == LimitsAdapter.monthlyLabel) {
          await app.setMonthlyLimit(r.value as Paise?);
        }
      } else if (r is BizAccount && ledgerIdOf(r.id) != null) {
        // Your own ledger accounts are edited in Nectar.
      } else {
        await app.saveBiz(r);
      }
    }
    await _resolved(i);
  }

  /// Keeps Nectar's version and puts it back in the sheet.
  Future<void> keepNectar(Incoming i) async {
    final id = i.change.id;
    if (id == null) return ignore(i);
    final st = _states(i.book);
    (st[i.change.stateKey] ??= TabState()).force.add(id);
    await _setStates(i.book, st);
    await _resolved(i);
  }

  /// Leaves a new sheet row out of Nectar (it's marked "skip" in the sheet).
  Future<void> ignore(Incoming i) async {
    final st = _states(i.book);
    (st[i.change.stateKey] ??= TabState()).ignored.add(i.change.canon);
    await _setStates(i.book, st);
    await _resolved(i);
  }

  /// Approves every change that reads cleanly.
  Future<int> approveAllClean() async {
    var n = 0;
    for (final i in [...incoming]) {
      if (i.change.kind == ChangeKind.removed ||
          (i.change.parsed?.ok ?? false)) {
        await approve(i);
        n++;
      }
    }
    return n;
  }
}
