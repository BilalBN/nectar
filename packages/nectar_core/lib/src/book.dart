import 'business/model.dart';
import 'companies.dart';
import 'recurring.dart';
import 'ids.dart';
import 'import_personal_sheet.dart';
import 'ledger.dart';
import 'files.dart';
import 'model.dart';
import 'money.dart';
import 'quick_entry.dart';
import 'statement/statement.dart';
import 'validate.dart';

/// A card statement total you entered or imported, for the statement check.
class CardStatement {
  CardStatement({
    required this.cardId,
    required this.date,
    required this.total,
    this.dueDate,
  });
  final String cardId;
  final DateTime date;
  final Paise total;
  final DateTime? dueDate;
}

/// The bank's own balance, typed in to compare with Nectar's.
class ActualBalance {
  ActualBalance(this.accountId, this.amount, this.asOf);
  final String accountId;
  final Paise amount;
  final DateTime asOf;
}

/// An entry waiting in Needs review because something is missing or unknown.
class ReviewItem {
  ReviewItem({
    required this.id,
    required this.raw,
    required this.issues,
    this.source = 'Sheet',
  });
  final String id;
  final RawEntry raw;
  final List<Issue> issues;
  final String source;
}

/// Something due soon: a card bill or a recurring payment.
class DueItem {
  DueItem({
    required this.title,
    required this.date,
    required this.amount,
    this.accountId,
    this.recurringId,
    this.isCard = false,
  });
  final String title;
  final DateTime date;
  final Paise amount;
  final String? accountId;
  final String? recurringId;
  final bool isCard;
}

/// Everything Nectar keeps: the single source the apps read and change.
class NectarBook {
  NectarBook({
    required this.startDate,
    List<Account>? accounts,
    List<Party>? parties,
    List<Txn>? txns,
    List<Recurring>? recurring,
    List<Category>? categories,
    List<String>? entities,
    this.monthlyLimit,
    List<ReviewItem>? review,
    List<CardStatement>? statements,
    Map<String, ActualBalance>? actuals,
    Companies? companies,
    Map<String, StatementLayout>? layouts,
    List<String>? ownerNames,
    BusinessBook? business,
    List<Attachment>? attachments,
  }) : attachments = attachments ?? [],
       ownerNames = ownerNames ?? [],
       companies = companies ?? Companies(),
       business = business ?? BusinessBook(),
       layouts = layouts ?? {},
       accounts = accounts ?? [],
       parties = parties ?? [],
       txns = txns ?? [],
       recurring = recurring ?? [],
       categories = categories ?? [],
       entities = entities ?? ['Personal'],
       review = review ?? [],
       statements = statements ?? [],
       actuals = actuals ?? {};

  /// Starts a book from the Personal Finance sheet. Rows that failed the
  /// checks land in [review].
  factory NectarBook.fromImport(PersonalSheetImport imp) => NectarBook(
    startDate: imp.startDate,
    accounts: List.of(imp.accounts),
    parties: List.of(imp.parties),
    txns: List.of(imp.txns),
    recurring: List.of(imp.recurring),
    categories: List.of(imp.categories),
    entities: List.of(imp.entities),
    monthlyLimit: imp.monthlyLimit,
    review: [
      for (final p in imp.problems)
        ReviewItem(id: newId(), raw: p.raw, issues: p.issues),
    ],
  );

  DateTime startDate;
  final List<Account> accounts;
  final List<Party> parties;
  final List<Txn> txns;
  final List<Recurring> recurring;
  final List<Category> categories;
  final List<String> entities;
  Paise? monthlyLimit;
  final List<ReviewItem> review;
  final List<CardStatement> statements;
  final Map<String, ActualBalance> actuals;

  /// Which companies are shown together, and renames like C4B → Gridnova.
  Companies companies;

  /// Statement layouts you set by hand, by bank.
  final Map<String, StatementLayout> layouts;

  /// Your name as banks write it ("Bilal Bin Nazar"), to recognise money
  /// moving between your own accounts in statements.
  final List<String> ownerNames;

  /// Projects, vendors, client and vendor payments (the business side).
  BusinessBook business;

  /// Bills, invoices and other files attached to entries (records only;
  /// the files themselves live in Google Drive and on devices).
  final List<Attachment> attachments;

  /// Entries you said count as a regular payment, by entry id → regular
  /// payment id ('' = "not a regular payment"). Others are matched by
  /// amount, category, account and day.
  final Map<String, String> recurringLinks = {};

  /// Entries you said do (true) or don't (false) count in monthly spend.
  /// The rest follow [defaultInSpend].
  final Map<String, bool> spendOverrides = {};

  /// Each syncing device, by id: its name and the Nectar version it runs.
  final Map<String, Map<String, Object?>> devices = {};

  /// Companies offered for a new entry on [date]: a replaced name is hidden
  /// from its rename date on (old entries keep it).
  List<String> entitiesOn(DateTime date) => [
    for (final e in entities)
      if (!companies.isRetired(e, date)) e,
  ];

  /// Categories Nectar adds to every book, to split up "Shopping and
  /// Personal Care".
  static const extraCategories = [
    'Clothing and Footwear',
    'Cosmetics and Grooming',
    'Home and Kitchen',
    'Electronics and Home Appliances',
  ];

  /// The [extraCategories] this book doesn't have yet.
  List<String> get missingCategories => [
    for (final c in extraCategories)
      if (!categories.any((x) => normalizeName(x.name) == normalizeName(c))) c,
  ];

  /// Shows Gridnova under C4B when both exist and nothing was set yet.
  /// Returns true if it changed anything.
  bool applyDefaultGroups() {
    if (companies.groups.isNotEmpty) return false;
    bool has(String n) => entities.any((e) => normalizeName(e) == n);
    if (has('gridnova') && has('c4b')) {
      final g = entities.firstWhere((e) => normalizeName(e) == 'gridnova');
      final c = entities.firstWhere((e) => normalizeName(e) == 'c4b');
      companies.groups[g] = c;
      return true;
    }
    return false;
  }

  Ledger get ledger => Ledger(
    accounts: accounts,
    parties: parties,
    txns: txns,
    startDate: startDate,
    monthlyLimit: monthlyLimit,
  );

  QuickEntry quickEntry({DateTime Function()? clock}) => QuickEntry(
    accounts: [
      for (final a in accounts)
        if (!a.archived) a,
    ],
    parties: [
      for (final p in parties)
        if (!p.archived) p,
    ],
    recurring: recurring,
    entities: entities,
    categories: [for (final c in categories) c.name],
    history: txns,
    clock: clock,
    entityOn: companies.isEmpty ? null : companies.nameOn,
  );

  Account? account(String? id) =>
      id == null ? null : accounts.where((a) => a.id == id).firstOrNull;
  Party? party(String? id) =>
      id == null ? null : parties.where((p) => p.id == id).firstOrNull;

  // ------------------------------------------------------------- changes

  /// Adds or replaces (same id) an entry, newest first in [txns].
  void saveTxn(Txn t) {
    final i = txns.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      txns[i] = t;
    } else {
      txns.add(t);
    }
  }

  void deleteTxn(String id) => txns.removeWhere((t) => t.id == id);

  void saveAccount(Account a) {
    final i = accounts.indexWhere((x) => x.id == a.id);
    if (i >= 0) {
      accounts[i] = a;
    } else {
      accounts.add(a);
    }
  }

  void setActualBalance(String accountId, Paise amount, DateTime asOf) =>
      actuals[accountId] = ActualBalance(accountId, amount, dateOnly(asOf));

  void addStatement(CardStatement s) {
    statements.removeWhere(
      (x) => x.cardId == s.cardId && dateOnly(x.date) == dateOnly(s.date),
    );
    statements.add(s);
  }

  CardStatement? latestStatement(String cardId) {
    final list = statements.where((s) => s.cardId == cardId).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list.firstOrNull;
  }

  /// Turns a confirmed draft into an entry. Returns the issues if it is not
  /// complete yet.
  (Txn?, List<Issue>) entryFromDraft(Draft d, {String? id}) {
    final issues = <Issue>[];
    if (d.amount == null || d.amount! <= 0) {
      issues.add(const Issue('amount', 'Add an amount'));
    }
    if (d.accountId == null) {
      issues.add(const Issue('account', 'Pick an account'));
    }
    if (d.type == TxnType.transfer) {
      if (d.toAccountId == null) {
        issues.add(const Issue('toAccount', 'Pick where the money goes'));
      } else if (d.toAccountId == d.accountId) {
        issues.add(
          const Issue('toAccount', 'From and to are the same account'),
        );
      }
    }
    if (d.type.needsParty && d.partyId == null) {
      issues.add(Issue('party', '${d.type.label} needs a person or party'));
    }
    if (issues.isNotEmpty) return (null, issues);
    return (
      Txn(
        id: id ?? d.id ?? newId(),
        date: dateOnly(d.date),
        type: d.type,
        amount: d.amount!,
        accountId: d.accountId!,
        toAccountId: d.type == TxnType.transfer ? d.toAccountId : null,
        description: d.description.trim(),
        category: d.type == TxnType.transfer ? null : d.category,
        entity: d.type == TxnType.transfer ? null : d.entity,
        claim: d.type == TxnType.expense ? d.claim : Claim.none,
        partyId: d.partyId,
        source: TxnSource.typed,
        // Only when it's a claim and differs from the bill.
        claimAmount:
            d.type == TxnType.expense &&
                d.claim.isClaimable &&
                d.claimAmount != null &&
                d.claimAmount != d.amount
            ? d.claimAmount
            : null,
      ),
      const <Issue>[],
    );
  }

  /// Turns a held-back sheet row into an entry once its issues are fixed.
  (Txn?, List<Issue>) resolveReview(String reviewId, RawEntry fixed) {
    final issues = validateEntry(
      fixed,
      accounts: accounts,
      parties: parties,
      categories: [for (final c in categories) c.name],
    );
    if (issues.isNotEmpty) return (null, issues);
    Account byName(String n) => accounts.firstWhere((a) => a.answersTo(n));
    final t = Txn(
      id: newId(),
      date: dateOnly(fixed.date!),
      type: TxnType.fromLabel(fixed.type)!,
      amount: rupeesToPaise(fixed.amount!),
      accountId: byName(fixed.account!).id,
      toAccountId: fixed.toAccount == null ? null : byName(fixed.toAccount!).id,
      description: fixed.description?.trim() ?? '',
      category: fixed.category,
      entity: fixed.entity,
      claim: Claim.fromLabel(fixed.claim),
      partyId: fixed.party == null
          ? null
          : parties
                .where(
                  (p) => normalizeName(p.name) == normalizeName(fixed.party!),
                )
                .firstOrNull
                ?.id,
      notes: fixed.notes,
      source: TxnSource.sheet,
      sheetRef: fixed.ref,
    );
    txns.add(t);
    review.removeWhere((r) => r.id == reviewId);
    return (t, const <Issue>[]);
  }

  // --------------------------------------------------------- due soon

  /// Card bills and recurring payments due from [today] for [days] days.
  List<DueItem> dueSoon(DateTime today, {int days = 10}) {
    final t = dateOnly(today);
    final end = t.add(Duration(days: days));
    final l = ledger;
    final out = <DueItem>[];

    for (final c in accounts.where((a) => a.isCard && a.dueDay != null)) {
      final stmt = _lastStatementDate(c, t);
      if (stmt == null) continue;
      final due = _dueAfter(stmt, c.dueDay!);
      if (due.isBefore(t) || due.isAfter(end)) continue;
      final entered = statements
          .where((s) => s.cardId == c.id && dateOnly(s.date) == stmt)
          .firstOrNull;
      final billed = entered?.total ?? l.trackedStatementDue(c.id, stmt);
      final paid = txns
          .where(
            (x) =>
                x.type == TxnType.transfer &&
                x.toAccountId == c.id &&
                dateOnly(x.date).isAfter(stmt),
          )
          .fold<Paise>(0, (s, x) => s + x.amount);
      final left = billed - paid;
      if (left <= 100) continue;
      out.add(
        DueItem(
          title: c.name,
          date: entered?.dueDate ?? due,
          amount: left,
          accountId: c.id,
          isCard: true,
        ),
      );
    }

    for (final r in recurring) {
      if (r.paused) continue;
      // This month's, if it isn't paid yet (even if its day has passed),
      // else next month's.
      var date = _clampDay(t.year, t.month, r.dayOfMonth);
      if (recurringPaid(this, r, date.year, date.month) != null) {
        date = _clampDay(t.year, t.month + 1, r.dayOfMonth);
        if (recurringPaid(this, r, date.year, date.month) != null) continue;
      }
      if (date.isAfter(end)) continue;
      out.add(
        DueItem(
          title: r.name,
          date: date,
          amount: r.amount,
          accountId: r.accountId,
          recurringId: r.id,
        ),
      );
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  /// Most recent statement date on or before [today].
  DateTime? _lastStatementDate(Account c, DateTime today) {
    final day = c.statementDay;
    if (day == null) return null;
    var d = _clampDay(today.year, today.month, day);
    if (d.isAfter(today)) {
      d = _clampDay(today.year, today.month - 1, day);
    }
    return d;
  }

  DateTime _dueAfter(DateTime stmt, int dueDay) {
    var d = _clampDay(stmt.year, stmt.month, dueDay);
    if (!d.isAfter(stmt)) d = _clampDay(stmt.year, stmt.month + 1, dueDay);
    return d;
  }

  static DateTime _clampDay(int year, int month, int day) {
    final first = DateTime.utc(year, month);
    final last = DateTime.utc(first.year, first.month + 1, 0).day;
    return DateTime.utc(first.year, first.month, day > last ? last : day);
  }
}
