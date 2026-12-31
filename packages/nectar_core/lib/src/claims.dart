// Claims: expenses paid for a company that it pays back. Grouped by company
// heading (Gridnova under C4B, for example), with totals for each stage.
import 'book.dart';
import 'model.dart';
import 'money.dart';
import 'recurring.dart';

class ClaimEntry {
  ClaimEntry(this.txn, this.company);
  final Txn txn;

  /// The company name on the entry, as saved.
  final String company;
}

class CompanyClaims {
  CompanyClaims(this.heading, this.entries, {this.party, this.owed});

  /// The heading the companies sit under, e.g. "C4B".
  final String heading;
  final List<ClaimEntry> entries;

  /// The Dues person for this company, if there is one, and what it owes you
  /// overall (including older amounts from your sheet).
  final Party? party;
  final Paise? owed;

  Paise total(Claim stage) => entries
      .where((e) => e.txn.claim == stage)
      .fold(0, (s, e) => s + e.txn.toClaimBack);

  Paise get toClaim => total(Claim.toClaim);
  Paise get claimed => total(Claim.claimed);
  Paise get received => total(Claim.received);

  /// Still to come back: not claimed yet plus claimed but unpaid.
  Paise get outstanding => toClaim + claimed;

  /// Totals per company name inside the heading (C4B, Gridnova...).
  Map<String, Paise> byCompany({Set<Claim>? stages}) {
    final out = <String, Paise>{};
    for (final e in entries) {
      if (stages != null && !stages.contains(e.txn.claim)) continue;
      out[e.company] = (out[e.company] ?? 0) + e.txn.toClaimBack;
    }
    return out;
  }
}

/// Claim entries between [from] and [to] (inclusive), grouped by company
/// heading, biggest outstanding first.
List<CompanyClaims> claimsByCompany(
  NectarBook book, {
  DateTime? from,
  DateTime? to,
  Set<Claim> stages = const {Claim.toClaim, Claim.claimed, Claim.received},
}) {
  final f = from == null ? null : dateOnly(from);
  final e = to == null ? null : dateOnly(to);
  final groups = <String, List<ClaimEntry>>{};
  for (final t in book.txns) {
    if (t.type != TxnType.expense || !t.claim.isClaimable) continue;
    if (!stages.contains(t.claim)) continue;
    final company = t.entity;
    if (company == null || normalizeName(company) == 'personal') continue;
    final d = dateOnly(t.date);
    if (f != null && d.isBefore(f)) continue;
    if (e != null && d.isAfter(e)) continue;
    final heading = book.companies.groupOf(company);
    (groups[heading] ??= []).add(ClaimEntry(t, company));
  }
  final ledger = book.ledger;
  final out = <CompanyClaims>[];
  for (final g in groups.entries) {
    g.value.sort((a, b) => a.txn.date.compareTo(b.txn.date));
    final party = companyParty(book, g.key);
    out.add(
      CompanyClaims(
        g.key,
        g.value,
        party: party,
        owed: party == null ? null : ledger.due(party.id).net,
      ),
    );
  }
  out.sort((a, b) => b.outstanding.compareTo(a.outstanding));
  return out;
}

/// The Dues person for a company heading: same name as the heading or any
/// company shown under it.
Party? companyParty(NectarBook book, String heading) {
  final names = {
    normalizeName(heading),
    for (final g in book.companies.groups.entries)
      if (normalizeName(book.companies.groupOf(g.key)) ==
          normalizeName(heading))
        normalizeName(g.key),
  };
  return book.parties
          .where(
            (p) =>
                !p.archived &&
                p.kind == PartyKind.company &&
                names.contains(normalizeName(p.name)),
          )
          .firstOrNull ??
      book.parties
          .where((p) => !p.archived && names.contains(normalizeName(p.name)))
          .firstOrNull;
}

/// Spending by category between two dates, counted the way the sheet's
/// "personal spend" is: expenses minus refunds, plus loan EMIs repaid,
/// without SIP investments. For the given companies (null = all). Biggest
/// first.
List<({String category, Paise amount, int count})> spendByCategory(
  NectarBook book,
  DateTime from,
  DateTime to, {
  bool Function(String? entity)? include,
  bool withInvestments = false,
  bool withLeftOut = false,
}) {
  final f = dateOnly(from), e = dateOnly(to);
  final sums = <String, Paise>{};
  final counts = <String, int>{};
  final inSpend = inSpendChecker(book);
  for (final t in book.txns) {
    if (!isSpending(t) && !(withInvestments && isInvesting(t))) continue;
    if (!withLeftOut && !inSpend(t)) continue;
    final d = dateOnly(t.date);
    if (d.isBefore(f) || d.isAfter(e)) continue;
    // A company expense you claim only part of: the rest is yours.
    final mine = t.unclaimed;
    final Paise amount;
    if (include == null) {
      amount = t.amount;
    } else if (include(t.entity)) {
      amount = t.amount - mine;
    } else if (mine > 0 && include('Personal')) {
      amount = mine;
    } else {
      continue;
    }
    if (amount == 0) continue;
    final c = t.category ?? 'Uncategorised';
    final sign = t.type == TxnType.refund ? -1 : 1;
    sums[c] = (sums[c] ?? 0) + sign * amount;
    counts[c] = (counts[c] ?? 0) + 1;
  }
  final out = [
    for (final s in sums.entries)
      if (s.value > 0)
        (category: s.key, amount: s.value, count: counts[s.key]!),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
  return out;
}

/// Spending (and investments, if asked) in the range that's left out of
/// monthly spend: loan payoffs, and entries you switched off.
List<Txn> leftOutOfSpend(
  NectarBook book,
  DateTime from,
  DateTime to, {
  bool Function(String? entity)? include,
  bool withInvestments = false,
}) {
  final f = dateOnly(from), e = dateOnly(to);
  final inSpend = inSpendChecker(book);
  return [
    for (final t in book.txns)
      if ((isSpending(t) || (withInvestments && isInvesting(t))) &&
          !inSpend(t) &&
          !dateOnly(t.date).isBefore(f) &&
          !dateOnly(t.date).isAfter(e) &&
          (include == null || include(t.entity)))
        t,
  ];
}

/// Categories broad enough that a clearer one is worth suggesting.
const broadCategories = {'Shopping and Personal Care', 'Miscellaneous'};

/// Old entries whose words point to a clearer category, e.g. "Shirt from
/// Myntra" under Shopping and Personal Care → Clothing and Footwear. Only
/// suggestions: nothing changes until you approve.
List<({Txn txn, String to})> suggestCategoryChanges(NectarBook book) {
  final qe = book.quickEntry();
  final out = <({Txn txn, String to})>[];
  for (final t in book.txns) {
    if (t.type != TxnType.expense) continue;
    if (t.category != null && !broadCategories.contains(t.category)) continue;
    final k = qe.keywordCategoryFor(t.description);
    if (k == null || k == t.category || broadCategories.contains(k)) continue;
    out.add((txn: t, to: k));
  }
  out.sort((a, b) => b.txn.date.compareTo(a.txn.date));
  return out;
}

/// Money put into investments (SIPs): an expense under Investment and SIP,
/// or its refund.
bool isInvesting(Txn t) =>
    t.category == investmentCategory &&
    (t.type == TxnType.expense || t.type == TxnType.refund);

const investmentCategory = 'Investment and SIP';

/// Counts as spending: expenses and refunds (not SIP investments), and
/// loan EMIs repaid.
bool isSpending(Txn t) {
  if (t.category == 'Investment and SIP') return false;
  return t.type == TxnType.expense ||
      t.type == TxnType.refund ||
      (t.type == TxnType.repaid && t.category == 'EMI and Loan');
}
