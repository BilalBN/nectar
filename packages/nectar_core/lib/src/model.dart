import 'money.dart';

/// Transaction types, using the same words as the Personal Finance sheet.
enum TxnType {
  expense('Expense'),
  income('Income'),
  refund('Refund'),
  transfer('Transfer'),
  lent('Lent'),
  gotBack('Got Back'),
  borrowed('Borrowed'),
  repaid('Repaid');

  const TxnType(this.label);
  final String label;

  /// Money arrives in the transaction's own account.
  bool get isInflow =>
      this == income || this == refund || this == gotBack || this == borrowed;

  /// Money leaves the transaction's own account (a transfer leaves the
  /// source account and arrives in its to-account).
  bool get isOutflow =>
      this == expense || this == lent || this == repaid || this == transfer;

  bool get needsParty =>
      this == lent || this == gotBack || this == borrowed || this == repaid;

  static TxnType? fromLabel(String? s) {
    if (s == null) return null;
    final t = s.trim().toLowerCase();
    for (final v in values) {
      if (v.label.toLowerCase() == t) return v;
    }
    return null;
  }
}

enum AccountKind {
  bank('Bank'),
  creditCard('Credit Card'),
  wallet('Wallet'),
  cash('Cash');

  const AccountKind(this.label);
  final String label;

  static AccountKind fromLabel(String? s) {
    final t = (s ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.label.toLowerCase() == t) return v;
    }
    return bank;
  }
}

/// Whose money the account holds.
enum Ownership { own, company, thirdParty }

/// Reimbursement state, same words as the sheet's Reimbursable column.
enum Claim {
  none('No'),
  toClaim('To Claim'),
  claimed('Claimed'),
  received('Received');

  const Claim(this.label);
  final String label;

  bool get isClaimable => this != none;

  /// What the app calls each stage: To claim → Claimed → Settled. (The
  /// sheet keeps its own words, [label].)
  String get stage => switch (this) {
    none => 'No',
    toClaim => 'To claim',
    claimed => 'Claimed',
    received => 'Settled',
  };

  static Claim fromLabel(String? s) {
    final t = (s ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.label.toLowerCase() == t) return v;
    }
    if (t == 'settled') return received;
    return none;
  }
}

enum PartyKind {
  person('Person'),
  company('Company'),
  loan('Loan'),
  ownFund('Own Fund');

  const PartyKind(this.label);
  final String label;

  static PartyKind fromLabel(String? s) {
    final t = (s ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.label.toLowerCase() == t) return v;
    }
    return person;
  }
}

/// Where an entry came from.
enum TxnSource { typed, voice, sheet, statement, recurring, receipt, import }

class Account {
  Account({
    required this.id,
    required this.name,
    required this.kind,
    this.aliases = const [],
    this.ownership = Ownership.own,
    this.holder,
    this.last4,
    this.openingBalance = 0,
    this.cardLimit,
    this.statementDay,
    this.dueDay,
    this.archived = false,
  });

  final String id;

  /// Display name, e.g. "HDFC Bank".
  final String name;

  /// Other names the same account goes by, e.g. "Bilal - HDFC Savings" in
  /// the business sheet. Matching ignores case and extra spaces.
  final List<String> aliases;
  final AccountKind kind;
  final Ownership ownership;
  final String? holder;
  final String? last4;

  /// For banks, wallets and cash: money held on the start date.
  /// For cards: amount owed on the start date (positive = you owe).
  final Paise openingBalance;
  final Paise? cardLimit;
  final int? statementDay;
  final int? dueDay;

  /// Closed or no longer used: hidden from pickers and lists, but its past
  /// entries and balance stay.
  final bool archived;

  bool get isCard => kind == AccountKind.creditCard;

  Account copyWith({
    String? name,
    List<String>? aliases,
    AccountKind? kind,
    Ownership? ownership,
    String? holder,
    String? last4,
    Paise? openingBalance,
    Paise? cardLimit,
    int? statementDay,
    int? dueDay,
    bool? archived,
    bool clearCardDetails = false,
  }) => Account(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    aliases: aliases ?? this.aliases,
    ownership: ownership ?? this.ownership,
    holder: holder ?? this.holder,
    last4: last4 ?? this.last4,
    openingBalance: openingBalance ?? this.openingBalance,
    cardLimit: clearCardDetails ? null : cardLimit ?? this.cardLimit,
    statementDay: clearCardDetails ? null : statementDay ?? this.statementDay,
    dueDay: clearCardDetails ? null : dueDay ?? this.dueDay,
    archived: archived ?? this.archived,
  );

  bool answersTo(String text) {
    final t = normalizeName(text);
    if (normalizeName(name) == t) return true;
    return aliases.any((a) => normalizeName(a) == t);
  }
}

class Party {
  Party({
    required this.id,
    required this.name,
    this.kind = PartyKind.person,
    this.linkedAccountId,
    this.openingTheyOwe = 0,
    this.openingIOwe = 0,
    this.notes,
    this.archived = false,
  });

  final String id;
  final String name;
  final PartyKind kind;

  /// An account whose transfers count as borrowing from / repaying this
  /// party (the sheet's "Linked Account").
  final String? linkedAccountId;
  final Paise openingTheyOwe;
  final Paise openingIOwe;
  final String? notes;

  /// Settled and no longer used: hidden from pickers and Dues, history kept.
  final bool archived;

  Party copyWith({
    String? name,
    PartyKind? kind,
    String? linkedAccountId,
    bool clearLinkedAccount = false,
    Paise? openingTheyOwe,
    Paise? openingIOwe,
    String? notes,
    bool? archived,
  }) => Party(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    linkedAccountId: clearLinkedAccount
        ? null
        : linkedAccountId ?? this.linkedAccountId,
    openingTheyOwe: openingTheyOwe ?? this.openingTheyOwe,
    openingIOwe: openingIOwe ?? this.openingIOwe,
    notes: notes ?? this.notes,
    archived: archived ?? this.archived,
  );
}

/// What a business-tagged ledger entry is.
enum BizTagKind {
  vendorPayment,
  receipt,
  expense,

  /// Money a billing partner (Antcep) passed on to you.
  release,

  /// Money moved between a business account (a company's or someone
  /// else's) and one in your ledger, or between two ledger accounts.
  transfer,
}

/// Marks a ledger entry as business money: a vendor payment, a client's
/// payment or a project expense. The business side reads these, so money
/// through your own accounts is written down once.
class BizTag {
  const BizTag({
    required this.kind,
    this.projectId,
    this.vendorId,
    this.lineId,
    this.gstPct = 0,
    this.tdsPct = 0,
    this.invoiceBase,
    this.billable = false,
    this.expenseCategory,
    this.milestone,
    this.docNo,
    this.wasType,
    this.company,
    this.account,
  });

  final BizTagKind kind;

  /// Transfer only: the business account on the other side ("Srilekshmi
  /// Amal Kotak"). Null when both sides are ledger accounts.
  final String? account;

  /// Release only: the company that paid it out (Antcep).
  final String? company;

  /// Null for a vendor advance not yet tied to a project.
  final String? projectId;
  final String? vendorId;
  final String? lineId;

  /// Vendor payment: their GST and the TDS you held. Receipt: the GST on
  /// your invoice and the TDS the client cut.
  final double gstPct;
  final double tdsPct;

  /// Receipt only: the invoice amount before GST (worked out when empty).
  final Paise? invoiceBase;
  final bool billable;
  final String? expenseCategory;
  final String? milestone;

  /// Invoice number (yours or the vendor's).
  final String? docNo;

  /// The entry's type before you said it was for business (e.g. Lent), so
  /// it can go back.
  final TxnType? wasType;

  BizTag copyWith({
    BizTagKind? kind,
    String? projectId,
    String? vendorId,
    String? lineId,
    bool clearProject = false,
    bool clearLine = false,
    double? gstPct,
    double? tdsPct,
    Paise? invoiceBase,
    bool? billable,
    String? expenseCategory,
    String? milestone,
    String? docNo,
    TxnType? wasType,
    String? company,
    String? account,
  }) => BizTag(
    kind: kind ?? this.kind,
    company: company ?? this.company,
    account: account ?? this.account,
    projectId: clearProject ? null : projectId ?? this.projectId,
    vendorId: vendorId ?? this.vendorId,
    lineId: clearLine ? null : lineId ?? this.lineId,
    gstPct: gstPct ?? this.gstPct,
    tdsPct: tdsPct ?? this.tdsPct,
    invoiceBase: invoiceBase ?? this.invoiceBase,
    billable: billable ?? this.billable,
    expenseCategory: expenseCategory ?? this.expenseCategory,
    milestone: milestone ?? this.milestone,
    docNo: docNo ?? this.docNo,
    wasType: wasType ?? this.wasType,
  );
}

/// The amount before GST, from what left the bank: net = base + GST - TDS,
/// each rounded to the rupee.
Paise baseFromNet(Paise net, double gst, double tds) {
  Paise round(num p) => ((p / 100).round()) * 100;
  var base = round(net / (1 + gst - tds));
  for (final d in const [0, 100, -100, 200, -200, 300, -300]) {
    final b = base + d;
    if (b + round(b * gst) - round(b * tds) == net) return b;
  }
  // Paise-level amounts: keep it exact rather than rounded.
  return (net / (1 + gst - tds)).round();
}

class Txn {
  Txn({
    required this.id,
    required this.date,
    required this.type,
    required this.amount,
    required this.accountId,
    this.toAccountId,
    this.description = '',
    this.category,
    this.entity,
    this.claim = Claim.none,
    this.partyId,
    this.notes,
    this.source = TxnSource.typed,
    this.sheetRef,
    this.business,
    this.claimAmount,
  });

  final String id;

  /// Calendar date (time part ignored).
  final DateTime date;
  final TxnType type;

  /// Always positive; [type] says which way it moves.
  final Paise amount;
  final String accountId;
  final String? toAccountId;
  final String description;
  final String? category;

  /// Personal, CAX, C4B, Antcep, Gridnova, External Work… stored as the name
  /// used at the time, so a later rename never rewrites history.
  final String? entity;
  final Claim claim;
  final String? partyId;
  final String? notes;
  final TxnSource source;

  /// Where this row lives in a sheet, e.g. "Log!255", for two-way sync.
  final String? sheetRef;

  /// Set when this is business money (see [BizTag]).
  final BizTag? business;

  /// What you claim back for it, when that isn't the whole bill: less
  /// (the rest is your own spending) or more (extras on top). Null: the
  /// whole amount.
  final Paise? claimAmount;

  /// What the claim is for: [claimAmount] if set, else the whole amount.
  Paise get toClaimBack => claimAmount ?? amount;

  /// The part of a company expense you're not claiming: yours, so it
  /// counts as personal spending.
  Paise get unclaimed =>
      type == TxnType.expense &&
          claim.isClaimable &&
          claimAmount != null &&
          claimAmount! < amount
      ? amount - claimAmount!
      : 0;

  Txn copyWith({
    DateTime? date,
    TxnType? type,
    Paise? amount,
    String? accountId,
    String? toAccountId,
    String? description,
    String? category,
    String? entity,
    Claim? claim,
    String? partyId,
    String? notes,
    TxnSource? source,
    String? sheetRef,
    BizTag? business,
    Paise? claimAmount,
    bool clearBusiness = false,
    bool clearToAccount = false,
    bool clearClaimAmount = false,
  }) => Txn(
    id: id,
    date: date ?? this.date,
    type: type ?? this.type,
    amount: amount ?? this.amount,
    accountId: accountId ?? this.accountId,
    toAccountId: clearToAccount ? null : toAccountId ?? this.toAccountId,
    description: description ?? this.description,
    category: category ?? this.category,
    entity: entity ?? this.entity,
    claim: claim ?? this.claim,
    partyId: partyId ?? this.partyId,
    notes: notes ?? this.notes,
    source: source ?? this.source,
    sheetRef: sheetRef ?? this.sheetRef,
    business: clearBusiness ? null : business ?? this.business,
    claimAmount: clearClaimAmount ? null : claimAmount ?? this.claimAmount,
  );
}

/// A monthly payment that Nectar offers as a one-tap confirm on its day.
class Recurring {
  Recurring({
    required this.id,
    required this.name,
    required this.matchWords,
    required this.amount,
    required this.dayOfMonth,
    required this.accountId,
    required this.type,
    this.category,
    this.entity,
    this.partyId,
    this.paused = false,
  });

  final String id;
  final String name;

  /// Optional words that point to it; amount, category, account and day
  /// are usually enough (see recurring.dart).
  final List<String> matchWords;
  final Paise amount;
  final int dayOfMonth;
  final String accountId;
  final TxnType type;
  final String? category;
  final String? entity;
  final String? partyId;

  /// Not expected for now: not shown as due.
  final bool paused;

  Recurring copyWith({
    String? name,
    List<String>? matchWords,
    Paise? amount,
    int? dayOfMonth,
    String? accountId,
    TxnType? type,
    String? category,
    String? entity,
    bool? paused,
  }) => Recurring(
    id: id,
    name: name ?? this.name,
    matchWords: matchWords ?? this.matchWords,
    amount: amount ?? this.amount,
    dayOfMonth: dayOfMonth ?? this.dayOfMonth,
    accountId: accountId ?? this.accountId,
    type: type ?? this.type,
    category: category ?? this.category,
    entity: entity ?? this.entity,
    partyId: partyId,
    paused: paused ?? this.paused,
  );
}

class Category {
  Category(this.name, {this.monthlyLimit});
  final String name;
  final Paise? monthlyLimit;
}

/// Lower-cases, trims and collapses spaces so "Dinesh " == "dinesh".
String normalizeName(String s) =>
    s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

DateTime dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);
