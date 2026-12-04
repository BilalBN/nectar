import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import 'store.dart';

enum Section { home, ledger, accounts, cards, dues, review, settings }

/// The app's one source of truth. Every change goes through here, is saved
/// straight away, and redraws the screens that use it.
class AppState extends ChangeNotifier {
  AppState(this.store, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  final BookStore store;
  final DateTime Function() clock;

  NectarBook? _book;
  NectarBook? get book => _book;
  bool loading = true;
  String? loadError;
  String? saveError;

  Section page = Section.home;

  /// The entry selected in the ledger, if any.
  String? selectedTxnId;

  QuickEntry? _quick;
  QuickEntry get quick => _quick ??= _book!.quickEntry(clock: clock);

  Ledger get ledger => _book!.ledger;
  DateTime get today => dateOnly(clock());

  Future<void> load() async {
    loading = true;
    notifyListeners();
    try {
      _book = await store.load();
      loadError = null;
    } catch (e) {
      loadError = '$e';
    }
    loading = false;
    _quick = null;
    notifyListeners();
  }

  Future<void> _changed() async {
    _quick = null;
    notifyListeners();
    try {
      await store.save(_book!);
      saveError = null;
    } catch (e) {
      saveError = 'Could not save: $e';
    }
    notifyListeners();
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

  /// Starts from the Personal Finance sheet. Returns how many rows need a
  /// look.
  Future<int> importSheet(List<int> bytes) async {
    final imp = PersonalSheetImport.fromXlsx(bytes);
    _book = NectarBook.fromImport(imp);
    page = _book!.review.isNotEmpty ? Section.review : Section.home;
    await _changed();
    return _book!.review.length;
  }

  /// Replaces everything with a restored backup.
  Future<void> replaceBook(NectarBook b) async {
    _book = b;
    selectedTxnId = null;
    page = Section.home;
    await _changed();
  }

  Future<void> startEmpty() async {
    _book = NectarBook(
      startDate: DateTime.utc(today.year, today.month),
      entities: ['Personal', 'CAX', 'C4B', 'Antcep', 'Gridnova'],
      accounts: [Account(id: 'acc-cash', name: 'Cash', kind: AccountKind.cash)],
    );
    await _changed();
  }

  // ----------------------------------------------------------- entries

  /// Saves a confirmed draft. Returns the issues if it isn't complete.
  Future<List<Issue>> saveDraft(Draft d, {String? editingId}) async {
    final (t, issues) = _book!.entryFromDraft(d, id: editingId);
    if (t == null) return issues;
    final old = editingId == null
        ? null
        : _book!.txns.where((x) => x.id == editingId).firstOrNull;
    // Keep where an edited entry came from (sheet row, import).
    final keep = old == null
        ? t
        : Txn(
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
            notes: old.notes,
            source: old.source,
            sheetRef: old.sheetRef,
          );
    _book!.saveTxn(keep);
    await _changed();
    return const [];
  }

  Future<void> deleteTxn(String id) async {
    _book!.deleteTxn(id);
    if (selectedTxnId == id) selectedTxnId = null;
    await _changed();
  }

  /// Fixes a held-back row by saving the corrected draft.
  Future<List<Issue>> fixReview(String reviewId, Draft d) async {
    final item = _book!.review.firstWhere((r) => r.id == reviewId);
    final (t, issues) = _book!.entryFromDraft(d);
    if (t == null) return issues;
    _book!.saveTxn(
      Txn(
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
        notes: item.raw.notes,
        source: TxnSource.sheet,
        sheetRef: item.raw.ref,
      ),
    );
    _book!.review.removeWhere((r) => r.id == reviewId);
    await _changed();
    return const [];
  }

  Future<void> dismissReview(String reviewId) async {
    _book!.review.removeWhere((r) => r.id == reviewId);
    await _changed();
  }

  /// A draft pre-filled from a held-back row, matching names to accounts.
  Draft draftFromReview(ReviewItem item) {
    final r = item.raw;
    final b = _book!;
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
    ..partyId = t.partyId;

  // ---------------------------------------------------------- accounts

  Future<void> setActualBalance(String accountId, Paise amount) async {
    _book!.setActualBalance(accountId, amount, today);
    await _changed();
  }

  Future<void> saveAccount(Account a) async {
    _book!.saveAccount(a);
    await _changed();
  }

  Future<void> addStatement(CardStatement s) async {
    _book!.addStatement(s);
    await _changed();
  }

  Future<void> setMonthlyLimit(Paise? limit) async {
    _book!.monthlyLimit = limit;
    await _changed();
  }
}
