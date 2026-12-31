import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../platform/problem_log.dart';
import 'file_vault.dart';
import 'sheets_sync.dart';

import 'store.dart';
import 'sync_api.dart';

/// Pages of the business side.
enum BizSection {
  dashboard,
  projects,
  pipeline,
  vendors,
  money,
  pnl,
  tax,
  accounts,
  toTag,

  /// Settings, opened from the business side: you stay in Business.
  settings,
}

/// How to settle a business payment whose ledger entry disagrees.
enum LinkFix {
  /// Link them as they are.
  link,

  /// Change the ledger entry to the business amount and date, then link.
  ledgerFollows,

  /// Undo the link.
  unlink,
}

enum Section {
  home,
  ledger,
  accounts,
  cards,
  dues,
  regular,
  claims,
  categories,
  review,
  settings,
}

/// Makes the HTTP client for a server; tests swap in a fake.
typedef ApiFactory = SyncApi Function(String server, String? token);

/// The app's one source of truth. Every change goes through here: it is
/// applied, recorded for sync, saved straight away, and sent to your other
/// devices shortly after.
class AppState extends ChangeNotifier {
  AppState(
    this.store, {
    DateTime Function()? clock,
    ApiFactory? api,
    this.deviceName = 'Device',
    this.autoSync = true,
    this.filesDir,
    this.appVersion = 'dev',
  }) : clock = clock ?? DateTime.now,
       _api = api ?? ((s, t) => SyncApi(s, token: t));

  final BookStore store;
  final DateTime Function() clock;
  final ApiFactory _api;
  final String deviceName;

  /// Off in tests, so nothing runs on timers.
  final bool autoSync;

  SyncedBook? _synced;
  NectarBook? get book => _synced?.book;
  SyncState? get syncState => _synced?.sync;

  bool loading = true;
  String? loadError;
  String? saveError;

  Section page = Section.home;

  /// The entry selected in the ledger, if any.
  String? selectedTxnId;

  QuickEntry? _quick;
  QuickEntry get quick => _quick ??= book!.quickEntry(clock: clock);

  Ledger get ledger => book!.ledger;
  DateTime get today => dateOnly(clock());

  // ------------------------------------------------------------ loading

  Future<void> load() async {
    loading = true;
    notifyListeners();
    try {
      _prefs = await store.loadPrefs();
      locked = lockEnabled;
      final saved = await store.load();
      if (saved != null) {
        final fresh = saved.sync == null;
        _synced = SyncedBook(saved.book, saved.sync ?? SyncState.fresh());
        // A book from before sync existed: record all of it once, so it
        // goes up when sync is set up.
        if (fresh) {
          _synced!.recordEverything();
          await store.save(book!, syncState!);
        }
        if (_addDefaults()) await store.save(book!, syncState!);
      }
      loadError = null;
    } catch (e) {
      loadError = '$e';
    }
    loading = false;
    _quick = null;
    _bizFigures = null;
    _bizBook = null;
    _bizTodo = null;
    notifyListeners();
    _startTimers();
    sheets.start();
    if (isSyncSetUp) unawaited(syncNow());
    if (autoSync && book != null) unawaited(files.process());
    if (autoSync && book != null) unawaited(autoBackupIfDue());
    if (autoSync && book != null) unawaited(lookForStatements());
    if (book != null) onBookChanged?.call();
  }

  /// Called after the book changes here, by sync, or on loading (payment
  /// reminders reschedule from it).
  void Function()? onBookChanged;

  Future<void> _changed() async {
    onBookChanged?.call();
    _quick = null;
    _bizFigures = null;
    _bizBook = null;
    _bizTodo = null;
    notifyListeners();
    await _save();
    notifyListeners();
    _syncSoon();
  }

  Future<void> _save() async {
    try {
      await store.save(book!, syncState!);
      saveError = null;
    } catch (e) {
      saveError = 'Could not save: $e';
    }
  }

  void go(Section p) {
    page = p;
    notifyListeners();
  }

  void select(String? txnId) {
    selectedTxnId = txnId;
    notifyListeners();
  }

  // ------------------------------------------------------------- setup

  /// Starts from (or refreshes with) the Personal Finance sheet. Returns
  /// how many rows need a look. On a synced book, entries no longer in the
  /// sheet are removed on every device.
  Future<int> importSheet(List<int> bytes) async {
    final imp = PersonalSheetImport.fromXlsx(bytes);
    await _replace(NectarBook.fromImport(imp));
    page = book!.review.isNotEmpty ? Section.review : Section.home;
    notifyListeners();
    return book!.review.length;
  }

  /// Replaces everything with a restored backup.
  Future<void> replaceBook(NectarBook b) async {
    await _replace(b);
    selectedTxnId = null;
    page = Section.home;
    notifyListeners();
  }

  Future<void> startEmpty() => _replace(
    NectarBook(
      startDate: DateTime.utc(today.year, today.month),
      entities: ['Personal', 'CAX', 'C4B', 'Antcep', 'Gridnova'],
      accounts: [Account(id: 'acc-cash', name: 'Cash', kind: AccountKind.cash)],
    ),
  );

  Future<void> _replace(NectarBook b) async {
    _synced = SyncedBook(b, syncState ?? SyncState.fresh());
    _synced!.recordEverything();
    _addDefaults();
    await _changed();
  }

  /// Newer categories and "Gridnova under C4B", added once to every book.
  bool _addDefaults() {
    final b = book;
    if (b == null) return false;
    var changed = false;
    for (final c in b.missingCategories) {
      _synced!.putCategory(Category(c));
      changed = true;
    }
    if (b.applyDefaultGroups()) {
      _synced!.saveSettings();
      changed = true;
    }
    return changed;
  }

  // ----------------------------------------------------------- entries

  /// Saves a confirmed draft. Returns the issues if it isn't complete.
  Future<List<Issue>> saveDraft(Draft d, {String? editingId}) async {
    final (t, issues) = book!.entryFromDraft(d, id: editingId);
    if (t == null) return issues;
    final old = editingId == null
        ? null
        : book!.txns.where((x) => x.id == editingId).firstOrNull;
    // A regular payment picked for it (from the due list, or its words):
    // kept only when it truly fits, since "SIP" names every SIP set.
    final pick = d.recurringId != null && old == null
        ? recurringChoice(book!, t, d.recurringId)?.id == d.recurringId
        : false;
    // Keep where an edited entry came from (sheet row, import).
    _synced!.putTxn(
      old == null
          ? t
          : _withOrigin(
              t,
              notes: old.notes,
              source: old.source,
              ref: old.sheetRef,
              business: old.business,
            ),
    );
    // Picked a regular payment (from the due list, its words, or by hand):
    // remember it, so the match never depends on guessing.
    if (pick) _synced!.linkRecurring(t.id, d.recurringId);
    // Said whether it counts in monthly spend: kept only when it differs
    // from what Nectar would decide.
    if (d.inSpend != null) {
      final def = defaultInSpend(
        book!,
        book!.txns.firstWhere((x) => x.id == t.id),
      );
      _synced!.setInSpend(t.id, d.inSpend == def ? null : d.inSpend);
    }
    await _changed();
    return const [];
  }

  /// Says whether an entry counts in monthly spend (null = Nectar decides).
  Future<void> setInSpend(String txnId, bool? counts) async {
    final t = book!.txns.where((x) => x.id == txnId).firstOrNull;
    if (t != null && counts == defaultInSpend(book!, t)) counts = null;
    _synced!.setInSpend(txnId, counts);
    await _changed();
  }

  // --------------------------------------------------- regular payments

  Future<void> saveRecurring(Recurring r) async {
    _synced!.putRecurring(r);
    await _changed();
  }

  Future<void> deleteRecurring(String id) async {
    _synced!.deleteRecurring(id);
    await _changed();
  }

  /// Says which regular payment an entry is ('' = none, null = let
  /// Nectar match it).
  Future<void> linkRecurring(String txnId, String? recurringId) async {
    _synced!.linkRecurring(txnId, recurringId);
    await _changed();
  }

  Txn _withOrigin(
    Txn t, {
    String? notes,
    required TxnSource source,
    String? ref,
    BizTag? business,
  }) => Txn(
    id: t.id,
    date: t.date,
    type: t.type,
    amount: t.amount,
    accountId: t.accountId,
    toAccountId: t.toAccountId,
    description: t.description,
    category: t.category,
    entity: t.entity,
    claim: t.claim,
    partyId: t.partyId,
    notes: notes,
    source: source,
    sheetRef: ref,
    business: business == null ? null : _keepTag(business, t),
  );

  /// A tag kept through an edit. A Lent entry that was tagged and is now
  /// shown as an expense keeps its tag; one changed to a transfer loses it.
  BizTag? _keepTag(BizTag tag, Txn t) =>
      t.type == TxnType.transfer ? null : tag;

  /// A ledger entry from your Personal Finance sheet, as it is there.
  Future<void> putSheetTxn(Txn t) async {
    _synced!.putTxn(t);
    await _changed();
  }

  /// Google Sheets sync (runs on the Mac).
  late SheetsSync sheets = SheetsSync(this);

  /// "0.8.2 (build 14)": shown in Settings and to the other devices.
  String appVersion;

  /// Where this device keeps attached files (tests pass a temp folder).
  final Directory? filesDir;

  /// Bills and other attached files.
  // A files folder given (tests): no Mac sandbox bookmarks for its Drive
  // folder, which only exist in the real app.
  late FileVault files = FileVault(
    this,
    root: filesDir,
    sandboxed: filesDir == null ? null : false,
  );

  Future<void> saveFileRecord(Attachment a) async {
    _synced!.putFile(a);
    await _changed();
  }

  Future<void> removeFileRecord(String id) async {
    _synced!.deleteFile(id);
    await _changed();
  }

  /// Light, dark, or following the Mac/phone ("system"). Each device
  /// keeps its own.
  String get appearance => pref('appearance') as String? ?? 'system';
  Future<void> setAppearance(String v) => setPref('appearance', v);

  /// Tells the other devices this one's name and Nectar version.
  void _announce() {
    final id = syncState?.deviceId;
    if (id == null || _synced == null) return;
    final now = book!.devices[id];
    if (now?['version'] == appVersion && now?['name'] == deviceName) return;
    _synced!.putDevice(id, {
      'name': deviceName,
      'version': appVersion,
      'at': clock().toUtc().toIso8601String(),
    });
  }

  /// The server, for relaying files (null without sync).
  SyncApi? get fileApi => isSyncSetUp ? _client() : null;
  BookCipher? get fileCipher =>
      isSyncSetUp ? BookCipher.fromBase64(syncState!.bookKey!) : null;

  Future<void> deleteTxn(String id) async {
    for (final a in book!.filesFor('txn:$id')) {
      await files.remove(a);
    }
    _synced!.deleteTxn(id);
    if (selectedTxnId == id) selectedTxnId = null;
    await _changed();
  }

  /// Fixes a held-back row by saving the corrected draft.
  Future<List<Issue>> fixReview(String reviewId, Draft d) async {
    final item = book!.review.firstWhere((r) => r.id == reviewId);
    final (t, issues) = book!.entryFromDraft(d);
    if (t == null) return issues;
    _synced!
      ..putTxn(
        _withOrigin(
          t,
          notes: item.raw.notes,
          source: TxnSource.sheet,
          ref: item.raw.ref,
        ),
      )
      ..deleteReview(reviewId);
    await _changed();
    return const [];
  }

  Future<void> dismissReview(String reviewId) async {
    _synced!.deleteReview(reviewId);
    await _changed();
  }

  /// A draft pre-filled from a held-back row, matching names to accounts.
  Draft draftFromReview(ReviewItem item) {
    final r = item.raw;
    final b = book!;
    String? acc(String? n) => n == null
        ? null
        : b.accounts.where((a) => a.answersTo(n)).firstOrNull?.id;
    final d = Draft(text: r.description ?? '', date: r.date ?? today)
      ..type = TxnType.fromLabel(r.type) ?? TxnType.expense
      ..amount = r.amount == null ? null : rupeesToPaise(r.amount!)
      ..accountId = acc(r.account)
      ..toAccountId = acc(r.toAccount)
      ..description = r.description ?? ''
      ..category = r.category
      ..entity = r.entity
      ..claim = Claim.fromLabel(r.claim)
      ..partyId = r.party == null
          ? null
          : b.parties
                .where((p) => normalizeName(p.name) == normalizeName(r.party!))
                .firstOrNull
                ?.id;
    for (final i in item.issues) {
      d.confidence[i.field] = Confidence.low;
    }
    return d;
  }

  /// A draft for editing an existing entry.
  Draft draftFromTxn(Txn t) => Draft(text: t.description, date: t.date)
    ..type = t.type
    ..amount = t.amount
    ..accountId = t.accountId
    ..toAccountId = t.toAccountId
    ..description = t.description
    ..category = t.category
    ..entity = t.entity
    ..claim = t.claim
    ..claimAmount = t.claimAmount
    ..partyId = t.partyId;

  // ---------------------------------------------------------- accounts

  Future<void> setActualBalance(String accountId, Paise amount) async {
    _synced!.setActual(accountId, amount, today);
    await _changed();
  }

  Future<void> saveAccount(Account a) async {
    _synced!.putAccount(a);
    await _changed();
  }

  Future<void> addStatement(CardStatement s) async {
    _synced!.putStatement(s);
    await _changed();
  }

  Future<void> setMonthlyLimit(Paise? limit) async {
    _synced!.setMeta(monthlyLimit: limit, clearLimit: limit == null);
    await _changed();
  }

  /// Adds a new account or card.
  Future<Account> addAccount(Account a) async {
    final added = Account(
      id: newId(),
      name: a.name,
      kind: a.kind,
      aliases: a.aliases,
      ownership: a.ownership,
      holder: a.holder,
      last4: a.last4,
      openingBalance: a.openingBalance,
      cardLimit: a.cardLimit,
      statementDay: a.statementDay,
      dueDay: a.dueDay,
    );
    _synced!.putAccount(added);
    await _changed();
    return added;
  }

  // ------------------------------------------------------------- dues

  Future<Party> saveParty(Party p, {bool isNew = false}) async {
    final saved = isNew
        ? Party(
            id: newId(),
            name: p.name,
            kind: p.kind,
            linkedAccountId: p.linkedAccountId,
            openingTheyOwe: p.openingTheyOwe,
            openingIOwe: p.openingIOwe,
            notes: p.notes,
          )
        : p;
    _synced!.putParty(saved);
    await _changed();
    return saved;
  }

  // -------------------------------------------------------- categories

  Future<void> addCategory(String name) async {
    final n = name.trim();
    if (n.isEmpty ||
        book!.categories.any(
          (c) => normalizeName(c.name) == normalizeName(n),
        )) {
      return;
    }
    _synced!.putCategory(Category(n));
    await _changed();
  }

  /// Sets a category's monthly limit (null: none). A category not in
  /// Nectar yet is added.
  Future<void> setCategoryLimit(String name, Paise? limit) async {
    final old = book!.categories
        .where((c) => normalizeName(c.name) == normalizeName(name))
        .firstOrNull;
    _synced!.putCategory(
      Category(old?.name ?? name.trim(), monthlyLimit: limit),
    );
    await _changed();
  }

  /// Renames a category and moves its entries with it.
  Future<void> renameCategory(String from, String to) async {
    final n = to.trim();
    if (n.isEmpty || n == from) return;
    final old = book!.categories.where((c) => c.name == from).firstOrNull;
    if (!book!.categories.any((c) => c.name == n)) {
      _synced!.putCategory(Category(n, monthlyLimit: old?.monthlyLimit));
    }
    for (final t in [...book!.txns.where((t) => t.category == from)]) {
      _synced!.putTxn(t.copyWith(category: n));
    }
    _synced!.deleteCategory(from);
    await _changed();
  }

  /// Moves entries to another category (after you approve).
  Future<void> moveToCategory(Iterable<String> txnIds, String category) async {
    final ids = txnIds.toSet();
    for (final t in [...book!.txns.where((t) => ids.contains(t.id))]) {
      _synced!.putTxn(t.copyWith(category: category));
    }
    await _changed();
  }

  // ----------------------------------------------------------- claims

  Future<void> setClaimStage(Iterable<String> txnIds, Claim stage) async {
    final ids = txnIds.toSet();
    for (final t in [...book!.txns.where((t) => ids.contains(t.id))]) {
      _synced!.putTxn(t.copyWith(claim: stage));
    }
    await _changed();
  }

  /// A company paid you back: records the money coming in (Got back from
  /// the company in Dues) and marks the chosen claims as received.
  Future<void> recordClaimPayment({
    required String heading,
    required String accountId,
    required Paise amount,
    required DateTime date,
    Iterable<String> claimIds = const [],
  }) async {
    final b = book!;
    var party = companyParty(b, heading);
    if (party == null) {
      party = Party(id: newId(), name: heading, kind: PartyKind.company);
      _synced!.putParty(party);
    }
    _synced!.putTxn(
      Txn(
        id: newId(),
        date: dateOnly(date),
        type: TxnType.gotBack,
        amount: amount,
        accountId: accountId,
        description: '$heading - claims paid back',
        entity: heading,
        partyId: party.id,
      ),
    );
    final ids = claimIds.toSet();
    for (final t in [...b.txns.where((t) => ids.contains(t.id))]) {
      _synced!.putTxn(t.copyWith(claim: Claim.received));
    }
    await _changed();
  }

  // -------------------------------------------------------- companies

  Future<void> addCompany(String name) async {
    final n = name.trim();
    if (n.isEmpty ||
        book!.entities.any((e) => normalizeName(e) == normalizeName(n))) {
      return;
    }
    book!.entities.add(n);
    _synced!.saveSettings();
    await _changed();
  }

  /// Shows [company] under [heading] in claims and totals (null: on its own).
  Future<void> setCompanyGroup(String company, String? heading) async {
    final g = book!.companies.groups;
    if (heading == null || heading == company) {
      g.remove(company);
    } else {
      g[company] = heading;
    }
    _synced!.saveSettings();
    await _changed();
  }

  /// From [date], new entries use [to] instead of [from]. Past entries keep
  /// [from].
  Future<void> replaceCompany(String from, String to, DateTime date) async {
    final b = book!;
    if (!b.entities.any((e) => normalizeName(e) == normalizeName(to))) {
      b.entities.add(to.trim());
    }
    b.companies.renames
      ..removeWhere((r) => normalizeName(r.from) == normalizeName(from))
      ..add(CompanyRename(from: from, to: to.trim(), fromDate: date));
    _synced!.saveSettings();
    await _changed();
  }

  Future<void> undoReplaceCompany(String from) async {
    book!.companies.renames.removeWhere(
      (r) => normalizeName(r.from) == normalizeName(from),
    );
    _synced!.saveSettings();
    await _changed();
  }

  // ------------------------------------------------------- statements

  /// Your name as banks print it, for spotting transfers to yourself.
  Future<void> setOwnerNames(List<String> names) async {
    book!.ownerNames
      ..clear()
      ..addAll(names.map((n) => n.trim()).where((n) => n.isNotEmpty));
    _synced!.saveSettings();
    await _changed();
  }

  Future<void> saveLayout(StatementLayout l) async {
    book!.layouts[l.signature] = l;
    _synced!.saveSettings();
    await _changed();
  }

  /// Applies the statement fixes you approved, in one go.
  Future<void> applyStatementFixes({
    List<Txn> add = const [],
    List<Txn> update = const [],
    List<String> delete = const [],
    ({String accountId, Paise amount, DateTime asOf})? actual,
    ({String accountId, Paise opening})? opening,
  }) async {
    for (final t in [...add, ...update]) {
      _synced!.putTxn(t);
    }
    for (final id in delete) {
      _synced!.deleteTxn(id);
    }
    if (actual != null) {
      _synced!.setActual(actual.accountId, actual.amount, actual.asOf);
    }
    if (opening != null) {
      final a = book!.account(opening.accountId)!;
      _synced!.putAccount(a.copyWith(openingBalance: opening.opening));
    }
    await _changed();
  }

  // ---------------------------------------------------------- business

  /// Showing the business side (projects, vendors) instead of personal.
  bool get businessMode => (_prefs['mode'] as String?) == 'business';
  BizSection bizPage = BizSection.dashboard;

  /// The project or vendor open on its page, if any.
  String? openProjectId;
  String? openVendorId;

  Future<void> setBusinessMode(bool on) async {
    await setPref('mode', on ? 'business' : 'personal');
  }

  /// The pipeline stage the Projects list is showing (null: all).
  ProjectStage? bizStage;

  void goBiz(
    BizSection p, {
    String? project,
    String? vendor,
    ProjectStage? stage,
    bool keepStage = false,
  }) {
    bizPage = p;
    openProjectId = project;
    openVendorId = vendor;
    if (!keepStage) bizStage = stage;
    notifyListeners();
  }

  BusinessFigures? _bizFigures;
  BusinessBook? _bizBook;
  BizTodo? _bizTodo;

  /// The business side as you see it: business-only records plus every
  /// ledger entry tagged as business money.
  BusinessBook get bizBook => _bizBook ??= effectiveBusiness(book!);
  BusinessFigures get biz => _bizFigures ??= BusinessFigures.of(bizBook);

  /// What needs you on the business side: tracker records to settle with
  /// the bank, and ledger entries that look like business.
  BizTodo get bizTodo => _bizTodo ??= BizTodo.of(book!);

  /// Companies for the business side: yours, not the clients'.
  List<String> get bizCompanies {
    final b = book!.business;
    final used = {
      for (final p in b.projects)
        if (p.company != null) normalizeName(p.company!),
    };
    return [
      for (final e in book!.entities)
        if (used.contains(normalizeName(e)) || b.isGstRegistered(e)) e,
      for (final p in b.projects)
        if (p.company != null &&
            !book!.entities.any(
              (e) => normalizeName(e) == normalizeName(p.company!),
            ))
          p.company!,
    ].fold<List<String>>([], (l, c) => l.contains(c) ? l : (l..add(c)));
  }

  Future<void> _bizChanged() {
    _bizFigures = null;
    _bizBook = null;
    _bizTodo = null;
    return _changed();
  }

  /// Saves any business record. Money through your own accounts (the ones
  /// in your ledger) is saved once, as a tagged ledger entry; company and
  /// third-party accounts keep business-only records.
  Future<void> saveBiz(Object record) async {
    if (record is BizTransfer) return _saveTransfer(record);
    final id = switch (record) {
      VendorPayment() => record.id,
      ClientReceipt() => record.id,
      ProjectExpense() => record.id,
      _ => null,
    };
    final acc = switch (record) {
      VendorPayment() => record.accountId,
      ClientReceipt() => record.accountId,
      ProjectExpense() => record.accountId,
      _ => null,
    };
    if (id == null || acc == null) {
      _synced!.putBiz(record);
      return _bizChanged();
    }
    final txnId = txnIdOf(id);
    final ledgerId = ledgerIdOf(acc);
    final old = txnId == null
        ? null
        : book!.txns.where((t) => t.id == txnId).firstOrNull;
    if (ledgerId == null) {
      // Moved to a company or third-party account: the ledger entry stops
      // being business money and the record lives on the business side.
      if (old != null) {
        _synced!.putTxn(withoutBizTag(old));
        _synced!.putBiz(_withId(record, newId()));
      } else {
        _synced!.putBiz(record);
      }
      return _bizChanged();
    }
    final date = switch (record) {
      VendorPayment() => record.date,
      ClientReceipt() => record.date,
      ProjectExpense() => record.date,
      _ => today,
    };
    if (txnId == null && date.isBefore(book!.startDate)) {
      // Before your ledger starts: it stays on the business side, on the
      // tracker's account for this ledger account.
      final tracker = book!.business.accounts
          .where((a) => a.ledgerAccountId == ledgerId)
          .firstOrNull;
      if (tracker != null) {
        _synced!.putBiz(switch (record) {
          VendorPayment() => record.copyWith(accountId: tracker.id),
          ClientReceipt() => record.copyWith(accountId: tracker.id),
          ProjectExpense() => record.copyWith(accountId: tracker.id),
          _ => record,
        });
        return _bizChanged();
      }
    }
    if (txnId == null && !id.startsWith(txnPrefix)) {
      // It was a business-only record (from the tracker); now it's in the
      // ledger, so the tracker's copy goes.
      if (book!.business.payments.any((p) => p.id == id) ||
          book!.business.receipts.any((p) => p.id == id) ||
          book!.business.expenses.any((p) => p.id == id)) {
        _synced!.deleteBiz(record);
      }
    }
    _synced!.putTxn(_ledgerEntryFor(record, ledgerId, old));
    await _bizChanged();
  }

  /// Money moved between business accounts. When one side is in your
  /// ledger, it's written down there once, tagged; otherwise it lives on
  /// the business side.
  Future<void> _saveTransfer(BizTransfer r) async {
    final txnId = txnIdOf(r.id);
    final old = txnId == null
        ? null
        : book!.txns.where((t) => t.id == txnId).firstOrNull;
    if (old != null && old.business?.kind == BizTagKind.release) {
      // Money from a billing partner: only its date and amount change here.
      _synced!.putTxn(old.copyWith(date: r.date, amount: r.amount));
      return _bizChanged();
    }
    final entry = r.date.isBefore(book!.startDate)
        ? null
        : ledgerEntryForTransfer(book!, r, id: old?.id ?? newId(), old: old);
    if (entry == null) {
      if (old != null) {
        _synced!.putTxn(withoutBizTag(old));
        _synced!.putBiz(r.copyWith(id: newId()));
      } else {
        _synced!.putBiz(r);
      }
      return _bizChanged();
    }
    if (txnId == null && book!.business.transfers.any((x) => x.id == r.id)) {
      _synced!.deleteBiz(r);
    }
    _synced!.putTxn(entry);
    await _bizChanged();
  }

  /// To tag: a business transfer goes into your ledger, as a new entry or
  /// on the one you already typed ([use]).
  Future<void> settleTransfer(TransferTodo x, {bool use = false}) async {
    final t = x.transfer;
    final entry = use && x.match != null
        ? tagAsTransfer(book!, x.match!, t)
        : ledgerEntryForTransfer(book!, t, id: newId());
    if (entry == null) return;
    _synced!.deleteBiz(t);
    _synced!.putTxn(entry);
    await _bizChanged();
  }

  /// To tag: this transfer stays only on the business side.
  Future<void> keepTransfer(TransferTodo x) async {
    book!.business.ignoredLinks.add(keepTransferKey(x.transfer));
    await saveBizSettings();
  }

  Object _withId(Object r, String id) => switch (r) {
    VendorPayment() => r.copyWith(id: id),
    ClientReceipt() => r.copyWith(id: id),
    ProjectExpense() => r.copyWith(id: id),
    _ => r,
  };

  /// The ledger entry for a business payment through your own account.
  Txn _ledgerEntryFor(Object r, String accountId, Txn? old) {
    final b = book!.business;
    final (date, amount, what, projectId) = switch (r) {
      VendorPayment() => (
        r.date,
        r.net,
        [
          b.vendor(r.vendorId)?.name,
          if (r.milestone != null && r.milestone!.isNotEmpty) r.milestone,
        ].whereType<String>().join(' - '),
        r.projectId,
      ),
      ClientReceipt() => (
        r.date,
        r.amount,
        [
          b.project(r.projectId)?.client ?? 'Client',
          if (r.description.isNotEmpty) r.description,
        ].join(' - '),
        r.projectId,
      ),
      ProjectExpense() => (r.date, r.amount, r.item, r.projectId),
      _ => throw ArgumentError('$r'),
    };
    final company = b.project(projectId)?.company;
    final out = r is! ClientReceipt;
    final tag = tagFromRecord(r, was: old?.business);
    if (old != null) {
      return withBizTag(
        old.copyWith(
          date: date,
          amount: amount,
          accountId: accountId,
          description: old.description.isEmpty ? what : old.description,
        ),
        tag,
      );
    }
    final personal =
        company == null || normalizeName(company) == normalizeName('Personal');
    return Txn(
      id: newId(),
      date: date,
      type: out ? TxnType.expense : TxnType.income,
      amount: amount,
      accountId: accountId,
      description: what,
      category: businessCategory,
      entity: company,
      claim: out && !personal ? Claim.toClaim : Claim.none,
      business: tag,
    );
  }

  /// Tags a ledger entry as business money.
  Future<void> tagTxn(String txnId, BizTag tag) async {
    final t = book!.txns.firstWhere((x) => x.id == txnId);
    _synced!.putTxn(withBizTag(t, tag));
    await _bizChanged();
  }

  /// Makes a ledger entry personal again (a Lent entry goes back to Lent).
  Future<void> untagTxn(String txnId) async {
    final t = book!.txns.firstWhere((x) => x.id == txnId);
    _synced!.putTxn(withoutBizTag(t));
    await _bizChanged();
  }

  /// Settles tracker records with the bank's entries: the bank's entries
  /// carry the tags and the tracker's copies go. With [addMissing], what
  /// the bank doesn't have becomes one new ledger entry.
  Future<void> settle(
    SettleGroup g, {
    List<Txn>? use,
    bool addMissing = false,
  }) async {
    _applyPlan(
      planSettle(book!, g, use: use, addMissing: addMissing, newId: newId),
    );
    _synced!.saveBizSettings();
    await _bizChanged();
  }

  void _applyPlan(SettlePlan plan) {
    // Remembered so importing the tracker again doesn't bring them back.
    book!.business.ignoredLinks.addAll(plan.settledKeys);
    for (final r in plan.remove) {
      _synced!.deleteBiz(r);
    }
    for (final t in plan.tagged) {
      _synced!.putTxn(t);
    }
    if (plan.added != null) _synced!.putTxn(plan.added!);
  }

  /// Settles every group whose bank entries add up exactly.
  Future<void> settleAllExact() async {
    for (final g in bizTodo.exact) {
      _applyPlan(planSettle(book!, g, newId: newId));
    }
    _synced!.saveBizSettings();
    await _bizChanged();
  }

  /// Keeps tracker records as they are (paid some way the ledger doesn't
  /// show). They stop being asked about.
  Future<void> keepAsIs(SettleGroup g) async {
    book!.business.ignoredLinks.addAll(g.records.map(keepKey));
    await saveBizSettings();
  }

  /// "Not business": stops suggesting a ledger entry.
  Future<void> notBusiness(String txnId) async {
    book!.business.ignoredLinks.add('$txnPrefix$txnId');
    await saveBizSettings();
  }

  /// The client said yes: every quoted line on the project becomes
  /// approved, the project becomes Confirmed, and the PO is noted.
  Future<void> approveEstimate(
    String projectId, {
    String? poNumber,
    DateTime? date,
  }) async {
    final b = book!.business;
    for (final l in b.lines.where(
      (l) => l.projectId == projectId && l.status == LineStatus.quoted,
    )) {
      _synced!.putBiz(l.copyWith(status: LineStatus.approved));
    }
    final p = b.project(projectId)!;
    if (p.status == ProjectStatus.lead || p.status == ProjectStatus.onHold) {
      _synced!.putBiz(p.copyWith(status: ProjectStatus.confirmed));
    }
    if (poNumber != null && poNumber.trim().isNotEmpty) {
      _synced!.putBiz(
        BizDocument(
          id: newId(),
          projectId: projectId,
          type: DocType.po,
          number: poNumber.trim(),
          date: date ?? today,
        ),
      );
    }
    await _bizChanged();
  }

  /// Deletes a business record. For money in your ledger, [alsoLedger]
  /// deletes the ledger entry too; otherwise it stays as a personal entry.
  Future<void> deleteBiz(Object record, {bool alsoLedger = false}) async {
    final id = switch (record) {
      VendorPayment() => record.id,
      ClientReceipt() => record.id,
      ProjectExpense() => record.id,
      BizTransfer() => record.id,
      _ => null,
    };
    final txnId = id == null ? null : txnIdOf(id);
    if (txnId != null) {
      final t = book!.txns.where((x) => x.id == txnId).firstOrNull;
      if (t != null) {
        if (alsoLedger) {
          _synced!.deleteTxn(t.id);
        } else {
          _synced!.putTxn(withoutBizTag(t));
        }
      }
    } else {
      _synced!.deleteBiz(record);
    }
    await _bizChanged();
  }

  Future<void> saveBizSettings() async {
    _synced!.saveBizSettings();
    await _bizChanged();
  }

  /// A company that bills clients for you (null: it doesn't).
  Future<void> setPartner(String company, PartnerTerms? terms) async {
    final p = book!.business.partners;
    terms == null
        ? p.remove(normalizeName(company))
        : p[normalizeName(company)] = terms;
    await saveBizSettings();
  }

  /// Vendor TDS for a month ("2026-10") deposited with the government.
  Future<void> setTdsDeposited(String month, bool on) async {
    final d = book!.business.tdsDeposited;
    on ? d.add(month) : d.remove(month);
    await saveBizSettings();
  }

  Future<void> setGstRegistered(String company, bool on) async {
    final g = book!.business.gstRegistered;
    g.removeWhere((c) => normalizeName(c) == normalizeName(company));
    if (on) g.add(company);
    await saveBizSettings();
  }

  /// Replaces the business side with an imported tracker, with business
  /// accounts linked to ledger accounts as chosen.
  Future<void> applyBusinessImport(
    BusinessSheetImport imp,
    Map<String, String?> ledgerFor,
  ) async {
    final b = imp.book;
    for (var i = 0; i < b.accounts.length; i++) {
      final l = ledgerFor[b.accounts[i].id];
      if (l != null) b.accounts[i] = b.accounts[i].copyWith(ledgerAccountId: l);
    }
    // Keep links you approved before, where the same records come back.
    b.gstRegistered.addAll(
      book!.business.gstRegistered.where(
        (c) =>
            !b.gstRegistered.any((x) => normalizeName(x) == normalizeName(c)),
      ),
    );
    b.ignoredLinks.addAll(book!.business.ignoredLinks);
    // Lines keep the ids your tags use; settled records stay settled.
    carryOver(book!.business, b);
    for (final c in imp.companies) {
      if (!book!.entities.any((e) => normalizeName(e) == normalizeName(c))) {
        book!.entities.add(c);
        _synced!.saveSettings();
      }
    }
    _synced!.replaceBusiness(b);
    bizPage = BizSection.dashboard;
    await _bizChanged();
  }

  Future<void> linkBizAccount(String bizAccountId, String? ledgerId) async {
    final a = book!.business.account(bizAccountId)!;
    _synced!.putBiz(
      a.copyWith(ledgerAccountId: ledgerId, clearLedger: ledgerId == null),
    );
    await _bizChanged();
  }

  // ------------------------------------------------- this device only

  Map<String, Object?> _prefs = {};

  /// Ask for fingerprint, Touch ID or the device PIN. On by default.
  bool get lockEnabled => (_prefs['lock'] as bool?) ?? true;

  /// What Home shows, in order (ids from homeItems). Per device.
  List<String> get homeLayout {
    final saved = (_prefs['home'] as List?)?.cast<String>();
    return saved ??
        const [
          'money',
          'cards',
          'spend',
          'owed',
          'spentAll',
          'income',
          'claims',
          'due',
          'companies',
          'spending',
          'dueList',
          'recent',
        ];
  }

  /// Lock again after this many minutes away (0: as soon as you leave;
  /// -1: only when Nectar starts).
  /// Defaults: 15 minutes on a phone; on the Mac only at start, since the
  /// Mac's own lock screen already guards it.
  int get lockAfterMinutes =>
      (_prefs['lockAfter'] as int?) ?? (Platform.isMacOS ? -1 : 15);

  /// True until unlocked after a restart, a time away, or Lock now.
  bool locked = false;

  /// The lock screen asks for the fingerprint by itself at most once per
  /// lock; after that it waits for Unlock.
  bool autoAsked = false;

  /// Ask for the fingerprint as soon as a locked Nectar is in front
  /// (pref 'unlockAsk': 'auto', the default, or 'tap').
  bool get askOnOpen => (_prefs['unlockAsk'] as String?) != 'tap';

  // --------------------------------------------------- daily backups

  /// How many daily backups stay in Drive.
  static const keepBackups = 30;

  BackupKey? get _autoKey => BackupKey.fromJson(_prefs['autoBackup']);

  /// This Mac saves a password-locked backup into Drive every day.
  bool get autoBackupOn => _autoKey != null;
  DateTime? get lastAutoBackup =>
      DateTime.tryParse(_prefs['lastAutoBackup'] as String? ?? '');
  String? autoBackupError;
  bool _backingUp = false;

  /// Turns daily backups on with [password] (needed to restore). Only the
  /// key made from it is kept on this Mac, not the password.
  Future<void> setUpAutoBackup(String password) async {
    final k = await Backup.keyFor(password);
    await setPref('autoBackup', k.toJson());
    await autoBackupIfDue(force: true);
  }

  Future<void> stopAutoBackup() async {
    await setPref('autoBackup', null);
    autoBackupError = null;
    notifyListeners();
  }

  /// Once a day (or now, with [force]): a backup into Drive's
  /// Nectar/Backups, keeping the newest [keepBackups]. The file's path, or
  /// null when nothing was written.
  Future<String?> autoBackupIfDue({bool force = false}) async {
    final k = _autoKey;
    if (k == null || book == null || !files.keepsDrive || _backingUp) {
      return null;
    }
    final now = clock();
    final last = lastAutoBackup?.toLocal();
    if (!force &&
        last != null &&
        last.year == now.year &&
        last.month == now.month &&
        last.day == now.day) {
      return null;
    }
    _backingUp = true;
    try {
      final dir = await files.driveSubfolder('Backups');
      if (dir == null) {
        autoBackupError = files.lastError ?? 'Can\'t reach the Drive folder.';
        return null;
      }
      final bytes = await Backup.sealWith(
        book!,
        k,
        now: now,
        device: deviceName,
        app: appVersion,
      );
      final f = File('${dir.path}/${Backup.fileName(now)}');
      await f.writeAsBytes(bytes, flush: true);
      await setPref('lastAutoBackup', now.toUtc().toIso8601String());
      final all = dir.listSync().whereType<File>().where((x) {
        final n = x.uri.pathSegments.last;
        return n.startsWith('nectar-backup-') && n.endsWith('.nectar');
      }).toList()..sort((a, b) => b.path.compareTo(a.path));
      for (final old in all.skip(keepBackups)) {
        await old.delete();
      }
      autoBackupError = null;
      return f.path;
    } catch (e, st) {
      autoBackupError = 'Daily backup failed: $e';
      ProblemLog.instance.note('Backup', e, st);
      return null;
    } finally {
      _backingUp = false;
      notifyListeners();
    }
  }

  /// Phone notifications before payments (on unless turned off).
  bool get remindersOn => (_prefs['reminders'] as bool?) ?? true;

  /// Bill photos taken in Nectar also go to the phone's gallery.
  bool get galleryCopy => (_prefs['galleryCopy'] as bool?) ?? true;

  /// The fingerprint prompt itself sends the app to the background for a
  /// moment; that mustn't lock it again.
  bool authenticating = false;
  DateTime? authEnded;

  /// Just back from the fingerprint prompt (its resume arrives a moment
  /// after it closes).
  bool get _justAuthenticated =>
      authenticating ||
      (authEnded != null && clock().difference(authEnded!).inSeconds < 3);

  /// Covered while in the app switcher, so balances don't show there.
  bool covered = false;
  DateTime? _leftAt;

  /// Call when the app goes to the background.
  void left({bool cover = false}) {
    if (_justAuthenticated) return;
    _leftAt ??= clock();
    if (cover && lockEnabled && !covered) {
      covered = true;
      notifyListeners();
    }
  }

  Object? pref(String key) => _prefs[key];

  Future<void> setPref(String key, Object? value) async {
    _prefs[key] = value;
    await store.savePrefs(_prefs);
    notifyListeners();
  }

  void unlock() {
    locked = false;
    lockedByHand = false;
    notifyListeners();
  }

  /// Locked on purpose (⌘L): the lock screen waits for Unlock instead of
  /// asking for the fingerprint straight away.
  bool lockedByHand = false;

  void lockNow({bool byHand = false}) {
    if (!lockEnabled) return;
    lockedByHand = byHand;
    locked = true;
    autoAsked = false;
    notifyListeners();
  }

  /// Set by the home-screen widget: open quick add (by voice or typing).
  ({bool voice})? pendingAdd;

  void requestAdd({required bool voice}) {
    pendingAdd = (voice: voice);
    notifyListeners();
  }

  // ------------------------------------------------------------- sync

  bool get isSyncSetUp => syncState?.isSetUp ?? false;
  bool syncing = false;
  String? syncError;
  bool syncOffline = false;
  int get pendingChanges => syncState?.outbox.length ?? 0;
  DateTime? get lastSynced => syncState?.lastSyncedAt;

  Timer? _soon;
  Timer? _every;
  bool _again = false;

  void _startTimers() {
    if (!autoSync) return;
    _every?.cancel();
    _every = Timer.periodic(const Duration(minutes: 1), (_) {
      if (isSyncSetUp) unawaited(syncNow());
      unawaited(autoBackupIfDue());
      unawaited(lookForStatements());
    });
  }

  // ------------------------------------------- statements saved from Gmail

  /// New statements in Nectar/Statements in your Drive folder (saved there
  /// from Gmail by the script in your Google account), not looked at yet.
  List<File> newStatements = const [];

  List<String> get _seenStatements =>
      ((pref('statementsSeen') as List?) ?? const []).cast<String>();

  /// Checks the Statements folder (Mac with a Drive folder only).
  Future<void> lookForStatements() async {
    if (!files.keepsDrive) return;
    try {
      final dir = await files.driveSubfolder('Statements');
      if (dir == null) return;
      final seen = _seenStatements.toSet();
      final found = [
        await for (final e in dir.list())
          if (e is File &&
              RegExp(
                r'\.(pdf|xlsx|csv)$',
                caseSensitive: false,
              ).hasMatch(e.path) &&
              !seen.contains(e.uri.pathSegments.last))
            e,
      ]..sort((a, b) => a.path.compareTo(b.path));
      final before = newStatements.map((f) => f.path).join('|');
      newStatements = found;
      if (found.map((f) => f.path).join('|') != before) notifyListeners();
    } on FileSystemException {
      // Drive not there right now: try again next minute.
    }
  }

  /// Looked at (or not wanted): stops showing as new. The file stays.
  Future<void> statementSeen(File f) async {
    final name = f.uri.pathSegments.last;
    final seen = [..._seenStatements, name];
    // The newest 500 are plenty to remember.
    await setPref(
      'statementsSeen',
      seen.length > 500 ? seen.sublist(seen.length - 500) : seen,
    );
    newStatements = [
      for (final x in newStatements)
        if (x.path != f.path) x,
    ];
    notifyListeners();
  }

  void _syncSoon() {
    if (!autoSync || !isSyncSetUp) return;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 2), () => unawaited(syncNow()));
  }

  /// Call when the app comes back to the front.
  void resumed() {
    final away = _leftAt;
    _leftAt = null;
    var changed = covered;
    covered = false;
    if (!_justAuthenticated &&
        lockEnabled &&
        away != null &&
        lockAfterMinutes >= 0 &&
        clock().difference(away).inSeconds >= lockAfterMinutes * 60 &&
        book != null) {
      locked = true;
      autoAsked = false;
      changed = true;
    }
    if (changed) notifyListeners();
    if (isSyncSetUp) unawaited(syncNow());
  }

  SyncApi _client() => _api(syncState!.serverUrl!, syncState!.deviceToken);

  /// Sends waiting changes and fetches new ones. Safe to call any time;
  /// overlapping calls are merged.
  Future<void> syncNow() async {
    if (!isSyncSetUp || book == null) return;
    if (syncing) {
      _again = true;
      return;
    }
    syncing = true;
    notifyListeners();
    try {
      final engine = SyncEngine(
        _synced!,
        BookCipher.fromBase64(syncState!.bookKey!),
        _client(),
      );
      _announce();
      final report = await engine.syncOnce(now: clock());
      if (autoSync) unawaited(files.process());
      syncError = null;
      syncOffline = false;
      if (report.applied > 0) {
        onBookChanged?.call();
        _quick = null;
        _bizFigures = null;
        _bizBook = null;
        _bizTodo = null;
      }
    } on SyncError catch (e) {
      syncError = e.message;
      ProblemLog.instance.note('Sync', e.message);
      syncOffline = e.offline;
    } catch (e) {
      syncError = e.toString().contains('SecretBox')
          ? 'Some changes were sealed with a different key. Check the recovery key you used.'
          : 'Sync stopped: $e';
    }
    await _save();
    syncing = false;
    notifyListeners();
    if (_again) {
      _again = false;
      await syncNow();
    }
  }

  /// First device: sign in to the server with the setup code from the
  /// droplet. With [recoveryKey], this device reads an existing book
  /// (all your other devices were lost); otherwise a new key is made.
  Future<void> setUpSync(
    String server,
    String setupCode, {
    String? recoveryKey,
  }) async {
    final api = _api(server, null);
    // A server that already holds a book was set up with a different key.
    // Setting up again would make a second, unreadable book: join instead.
    if (recoveryKey == null && await api.hasBook()) {
      throw SyncError(
        'This server already has a synced book. On this device choose “Join with a code” and scan the code from a device that’s already syncing. Lost them all? Tick “I lost all my devices” and enter your recovery key.',
      );
    }
    final token = await api.setup(setupCode.trim(), deviceName);
    final s = syncState!;
    s
      ..serverUrl = api.base
      ..deviceToken = token
      ..bookKey = recoveryKey == null
          ? BookCipher.newKey()
          : bookKeyFromRecovery(recoveryKey);
    if (recoveryKey != null) {
      // Start clean and take everything from the server.
      _synced = SyncedBook(_emptyBook(), _resetSync(s));
    }
    await _save();
    notifyListeners();
    await syncNow();
  }

  /// A code (and QR) for adding another device. Valid 15 minutes, once.
  Future<String> makeJoinCode() async {
    final invite = await _client().invite();
    return JoinCode(
      server: syncState!.serverUrl!,
      invite: invite,
      bookKey: syncState!.bookKey!,
    ).toString();
  }

  /// Joins this device to your synced book. Whatever was on this device
  /// is replaced by the synced book.
  Future<void> joinWithCode(String text) async {
    final code = JoinCode.parse(text);
    final api = _api(code.server, null);
    final token = await api.join(code.invite, deviceName);
    final s = _resetSync(syncState ?? SyncState.fresh())
      ..serverUrl = api.base
      ..deviceToken = token
      ..bookKey = code.bookKey;
    _synced = SyncedBook(_emptyBook(), s);
    page = Section.home;
    await _save();
    notifyListeners();
    await syncNow();
  }

  Future<(List<Map<String, Object?>>, String)> devices() => _client().devices();

  Future<void> removeDevice(String id) => _client().removeDevice(id);

  /// Signs this device out of sync. The book stays on this device.
  Future<void> leaveSync() async {
    final s = syncState!;
    s
      ..serverUrl = null
      ..deviceToken = null
      ..bookKey = null
      ..lastSeq = 0;
    syncError = null;
    await _save();
    notifyListeners();
  }

  String? get recoveryKey =>
      syncState?.bookKey == null ? null : recoveryKeyText(syncState!.bookKey!);

  NectarBook _emptyBook() =>
      NectarBook(startDate: DateTime.utc(today.year, today.month));

  SyncState _resetSync(SyncState s) => SyncState(deviceId: s.deviceId);

  @override
  void dispose() {
    _soon?.cancel();
    _every?.cancel();
    super.dispose();
  }
}

/// A readable name for this device, shown in the device list.
String thisDeviceName() {
  if (Platform.isMacOS) {
    return 'Mac (${Platform.localHostname.split('.').first})';
  }
  if (Platform.isAndroid) return 'Android phone';
  if (Platform.isIOS) return 'iPhone';
  return 'Device';
}
