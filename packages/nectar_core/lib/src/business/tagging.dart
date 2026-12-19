// Turning business money into tagged ledger entries.
//
// * settleGroups: records from the tracker that went through your own
//   accounts are already in your ledger in some form. Matched by vendor (or
//   client) and project totals, not by date, so "40,000 on 19 Oct" in the
//   sheet pairs with "15,000 on 19 Oct + 25,000 on 13 Nov" in the bank.
// * untaggedBusiness: ledger entries that look like business money but
//   aren't tagged yet (a vendor's name, "Client or Vendor Payment", money
//   lent to someone who is really a vendor).
import '../book.dart';
import '../model.dart';
import 'effective.dart';
import 'model.dart';
import '../money.dart';
import 'transfers.dart';

const businessCategory = 'Client or Vendor Payment';

final _wordRe = RegExp(r'[a-z0-9]{3,}');
const _skip = {
  'the', 'and', 'for', 'payment', 'paid', 'pay', 'advance', 'from', 'with', //
  'design', 'project', 'phase', 'account', 'bank', 'savings', 'current',
  'work', 'full', 'application', 'development', 'lending', 'lent', 'repaid',
  'credit', 'card', 'transfer', 'hdfc', 'upi', 'bilal', 'personal',
};

Set<String> words(Iterable<String?> xs) => {
  for (final x in xs)
    if (x != null)
      for (final m in _wordRe.allMatches(x.toLowerCase()))
        if (!_skip.contains(m[0])) m[0]!,
};

/// Words that name a project: its code's first part ("ibm" for IBM-007) and
/// the distinctive words of its name.
Set<String> projectWords(Project p) => {
  ...words([p.code.split(RegExp(r'[-\s]')).first]),
  ...words([p.name]).where((w) => w.length >= 4),
};

String _txnText(NectarBook book, Txn t) => [
  t.description,
  t.notes,
  book.parties.where((p) => p.id == t.partyId).firstOrNull?.name,
].whereType<String>().join(' ');

/// A ledger entry's direction: money out of [t.accountId] or into it.
bool _isOut(Txn t) => t.type.isOutflow;

// ------------------------------------------------------------------ settle

enum SettleKind { vendorPayments, receipts, expenses }

class SettleGroup {
  SettleGroup({
    required this.key,
    required this.kind,
    required this.title,
    required this.records,
    required this.candidates,
    this.exact,
    this.alreadyLinked = false,
  });

  /// "pay|vendor-mahesh|proj-ibm-007".
  final String key;
  final SettleKind kind;

  /// "Mahesh · IBM-007".
  final String title;

  /// The tracker's records (VendorPayment, ClientReceipt or ProjectExpense).
  final List<Object> records;

  /// Ledger entries that could be the same money, best first.
  final List<Txn> candidates;

  /// The entries that add up exactly to the tracker's total, if any.
  final List<Txn>? exact;

  /// You already linked these in 0.4: they convert without asking.
  final bool alreadyLinked;

  /// Before your ledger starts, so it can't be there: it stays as the
  /// tracker has it.
  bool beforeLedger = false;

  /// The bank entries to use: the exact set, or else the ones naming the
  /// vendor (or client) that fit inside the tracker's total.
  late final List<Txn> bank = exact ?? _fit(candidates, sheetTotal, strong);

  /// Words that make a candidate a strong one (the vendor's or client's name).
  Set<String> strong = const {};

  Paise get bankTotal => bank.fold(0, (a, t) => a + t.amount);

  /// What the tracker has that the bank doesn't (positive), or the other
  /// way round (negative).
  Paise get gap => sheetTotal - bankTotal;

  /// What left (or reached) the bank, by the tracker.
  Paise get sheetTotal => records.fold(0, (a, r) => a + _bankAmount(r));

  DateTime get firstDate =>
      records.map(_dateOf).reduce((a, b) => a.isBefore(b) ? a : b);
}

Paise _bankAmount(Object r) => switch (r) {
  VendorPayment() => r.net,
  ClientReceipt() => r.amount,
  ProjectExpense() => r.amount,
  _ => 0,
};

DateTime _dateOf(Object r) => switch (r) {
  VendorPayment() => r.date,
  ClientReceipt() => r.date,
  ProjectExpense() => r.date,
  _ => DateTime.utc(2000),
};

List<String> _linkedIds(Object r) => switch (r) {
  VendorPayment() => r.ledgerTxnIds,
  ClientReceipt() => r.ledgerTxnIds,
  ProjectExpense() => r.ledgerTxnIds,
  _ => const [],
};

/// The tag a group's records give a ledger entry.
BizTag tagFor(Object r) => switch (r) {
  VendorPayment() => BizTag(
    kind: BizTagKind.vendorPayment,
    projectId: r.projectId,
    vendorId: r.vendorId,
    lineId: r.lineId,
    gstPct: r.gstPct,
    tdsPct: r.tdsPct,
    milestone: r.milestone,
    docNo: r.vendorInvoiceNo,
  ),
  ClientReceipt() => BizTag(
    kind: BizTagKind.receipt,
    projectId: r.projectId,
    gstPct: r.gstPct,
    tdsPct: r.tdsPct,
    milestone: r.description.isEmpty ? null : r.description,
    docNo: r.invoiceNo,
  ),
  ProjectExpense() => BizTag(
    kind: BizTagKind.expense,
    projectId: r.projectId,
    billable: r.billable,
    expenseCategory: r.category,
  ),
  _ => throw ArgumentError('$r'),
};

List<SettleGroup> settleGroups(NectarBook book) {
  final b = book.business;
  final ledgerOf = {
    for (final a in b.accounts)
      if (a.ledgerAccountId != null) a.id: a.ledgerAccountId!,
  };
  final byId = {for (final t in book.txns) t.id: t};

  // Group the tracker's records on your own accounts.
  final groups = <String, List<Object>>{};
  void add(String key, Object r) {
    if (b.ignoredLinks.contains(keepKey(r))) return;
    (groups[key] ??= []).add(r);
  }

  for (final p in b.payments) {
    if (ledgerOf.containsKey(p.accountId)) {
      add('pay|${p.vendorId}|${p.projectId}', p);
    }
  }
  for (final r in b.receipts) {
    if (ledgerOf.containsKey(r.accountId)) add('in|${r.projectId}', r);
  }
  for (final e in b.expenses) {
    if (ledgerOf.containsKey(e.accountId)) {
      add('exp|${e.projectId}|${e.id}', e);
    }
  }

  final taken = <String>{
    for (final t in book.txns)
      if (t.business != null) t.id,
  };
  final out = <SettleGroup>[];
  final sorted = groups.entries.toList()
    ..sort((a, b) => _dateOf(a.value.first).compareTo(_dateOf(b.value.first)));
  for (final e in sorted) {
    final records = e.value;
    final first = records.first;
    final kind = switch (first) {
      VendorPayment() => SettleKind.vendorPayments,
      ClientReceipt() => SettleKind.receipts,
      _ => SettleKind.expenses,
    };
    final project = b.project(switch (first) {
      VendorPayment() => first.projectId,
      ClientReceipt() => first.projectId,
      ProjectExpense() => first.projectId,
      _ => null,
    });
    final vendor = first is VendorPayment ? b.vendor(first.vendorId) : null;
    final title = [
      vendor?.name ??
          (first is ClientReceipt
              ? 'From ${project?.client ?? 'client'}'
              : first is ProjectExpense
              ? first.item
              : ''),
      ?project?.code,
    ].where((x) => x.isNotEmpty).join(' · ');
    final total = records.fold<Paise>(0, (a, r) => a + _bankAmount(r));

    // Links you approved in 0.4.
    final linked = [
      for (final r in records)
        for (final id in _linkedIds(r)) ?byId[id],
    ];
    if (linked.isNotEmpty &&
        linked.length == {for (final t in linked) t.id}.length &&
        linked.fold<Paise>(0, (a, t) => a + t.amount) == total &&
        linked.every((t) => !taken.contains(t.id))) {
      taken.addAll(linked.map((t) => t.id));
      out.add(
        SettleGroup(
          key: e.key,
          kind: kind,
          title: title,
          records: records,
          candidates: linked,
          exact: linked,
          alreadyLinked: true,
        ),
      );
      continue;
    }

    final accounts = {
      for (final r in records)
        ledgerOf[switch (r) {
          VendorPayment() => r.accountId,
          ClientReceipt() => r.accountId,
          ProjectExpense() => r.accountId,
          _ => '',
        }],
    };
    final dates = records.map(_dateOf).toList()..sort();
    final from = dates.first.subtract(const Duration(days: 30));
    final to = dates.last.add(const Duration(days: 60));
    final names = {
      ...words([vendor?.name]),
      if (first is ClientReceipt) ...words([project?.client]),
      if (first is ProjectExpense) ...words([first.item]),
      if (project != null) ...projectWords(project),
      for (final r in records)
        if (r is VendorPayment) ...words([b.line(r.lineId)?.item]),
    };
    final wantOut = first is! ClientReceipt;
    final cands =
        book.txns.where((t) {
          if (taken.contains(t.id) || !accounts.contains(t.accountId)) {
            return false;
          }
          if (t.type == TxnType.transfer) return false;
          if (_isOut(t) != wantOut) return false;
          if (t.date.isBefore(from) || t.date.isAfter(to)) return false;
          return words([_txnText(book, t)]).intersection(names).isNotEmpty ||
              linked.any((l) => l.id == t.id);
        }).toList()..sort((a, b) {
          // Vendor's own name first, then nearest date.
          final va = words([_txnText(book, a)])
              .intersection(words([vendor?.name]))
              .length;
          final vb = words([_txnText(book, b)])
              .intersection(words([vendor?.name]))
              .length;
          if (va != vb) return vb.compareTo(va);
          return a.date
              .difference(dates.first)
              .inDays
              .abs()
              .compareTo(b.date.difference(dates.first).inDays.abs());
        });
    final exact = _subset(cands.take(10).toList(), total, 6);
    final g =
        SettleGroup(
            key: e.key,
            kind: kind,
            title: title,
            records: records,
            candidates: cands,
            exact: exact,
          )
          ..strong = words([
            vendor?.name ?? (first is ClientReceipt ? project?.client : null),
          ]);
    taken.addAll(g.bank.map((t) => t.id));
    out.add(g);
  }
  return out;
}

/// A tracker record by what it says, so it's recognised when the tracker
/// is imported again (imports give records new ids).
String recordPrint(Object r) {
  String d(DateTime x) => x.toIso8601String().substring(0, 10);
  return switch (r) {
    VendorPayment() => 'pay|${r.projectId}|${r.vendorId}|${d(r.date)}|${r.net}',
    ClientReceipt() => 'in|${r.projectId}|${d(r.date)}|${r.amount}',
    ProjectExpense() => 'exp|${r.projectId}|${d(r.date)}|${r.amount}',
    _ => '',
  };
}

/// What marks a tracker record you chose to keep as it is.
String keepKey(Object r) => 'keep:${recordPrint(r)}';

/// What marks a tracker record now kept in your ledger.
String settledKey(Object r) => 'settled:${recordPrint(r)}';

/// A tracker imported again: cost lines keep the ids your tags point at,
/// and records already moved into your ledger aren't brought back.
void carryOver(BusinessBook old, BusinessBook next) {
  final lineId = <String, String>{};
  String lineKey(CostLine l) =>
      '${l.projectId}|${l.vendorId}|${normalizeName(l.item)}';
  final oldLines = {for (final l in old.lines) lineKey(l): l.id};
  for (var i = 0; i < next.lines.length; i++) {
    final l = next.lines[i];
    final o = oldLines.remove(lineKey(l));
    if (o != null && o != l.id) {
      lineId[l.id] = o;
      next.lines[i] = l.copyWith(id: o);
    }
  }
  for (var i = 0; i < next.payments.length; i++) {
    final p = next.payments[i];
    final o = lineId[p.lineId];
    if (o != null) next.payments[i] = p.withLine(o);
  }
  final gone = old.ignoredLinks;
  next.payments.removeWhere((r) => gone.contains(settledKey(r)));
  next.receipts.removeWhere((r) => gone.contains(settledKey(r)));
  next.expenses.removeWhere((r) => gone.contains(settledKey(r)));
}

List<Txn> _fit(List<Txn> cands, Paise total, Set<String> strong) {
  if (strong.isEmpty) return const [];
  final out = <Txn>[];
  var sum = 0;
  final byDate = [...cands]..sort((a, b) => a.date.compareTo(b.date));
  for (final t in byDate) {
    final text = words([t.description, t.notes]);
    if (text.intersection(strong).isEmpty) continue;
    if (sum + t.amount > total) continue;
    out.add(t);
    sum += t.amount;
  }
  return out;
}

List<Txn>? _subset(List<Txn> pool, Paise target, int max) {
  List<Txn>? found;
  void go(int from, List<Txn> picked, Paise sum) {
    if (found != null) return;
    if (picked.isNotEmpty && sum == target) {
      found = [...picked];
      return;
    }
    if (picked.length == max) return;
    for (var i = from; i < pool.length && found == null; i++) {
      final next = sum + pool[i].amount;
      if (next > target) continue;
      go(i + 1, [...picked, pool[i]], next);
    }
  }

  go(0, [], 0);
  return found;
}

// ------------------------------------------------------------------- inbox

class TagSuggestion {
  TagSuggestion(this.txn, this.guess, this.reason, {this.newVendor});
  final Txn txn;

  /// A name that isn't a vendor yet ("Jibin" in "PDS Jibin Payment").
  final String? newVendor;

  /// Nectar's best guess; you check it before it's saved.
  final BizTag guess;

  /// "Mahesh is a vendor", "Client or Vendor Payment".
  final String reason;
}

/// When business money starts: a month before the first project or record.
DateTime? businessStart(BusinessBook b) {
  final ds = <DateTime>[
    for (final p in b.projects) ?p.start,
    for (final p in b.payments) p.date,
    for (final r in b.receipts) r.date,
  ];
  if (ds.isEmpty) return null;
  ds.sort();
  return ds.first.subtract(const Duration(days: 30));
}

/// Ledger entries on your own accounts that look like business money and
/// aren't tagged. Entries the tracker settle groups already account for are
/// left out.
List<TagSuggestion> untaggedBusiness(
  NectarBook book, {
  Set<String> exclude = const {},
}) {
  final b = book.business;
  final start = businessStart(b);
  if (start == null) return const [];
  final owner = words(book.ownerNames);
  final vendorWords = {
    for (final v in b.vendors)
      v.id: words([v.name, v.contact]).difference(owner),
  };
  // Names you've already tagged to a vendor ("Vinod" for Stackodile).
  final partyName = {for (final p in book.parties) p.id: p.name};
  for (final t in book.txns) {
    final v = t.business?.vendorId;
    if (v != null && t.partyId != null && vendorWords.containsKey(v)) {
      vendorWords[v] = {
        ...vendorWords[v]!,
        ...words([partyName[t.partyId]]),
      };
    }
  }
  final out = <TagSuggestion>[];
  for (final t in book.txns) {
    if (t.business != null || exclude.contains(t.id)) continue;
    if (b.ignoredLinks.contains('txn:${t.id}')) continue;
    if (t.type == TxnType.transfer || t.date.isBefore(start)) continue;
    final text = words([_txnText(book, t)]);
    Project? lineProject;
    var vendor = b.vendors.where((v) {
      final w = vendorWords[v.id]!;
      return w.isNotEmpty && w.intersection(text).isNotEmpty;
    }).firstOrNull;
    // "Paid to Vinod for Parallax": Parallax is a line of Stackodile's.
    if (vendor == null) {
      final byLine = {
        for (final l in b.lines)
          if (l.status == LineStatus.approved &&
              // Not your own lines: you don't pay yourself.
              (vendorWords[l.vendorId]?.isNotEmpty ?? false) &&
              words([l.item])
                  .where((w) => w.length >= 5)
                  .toSet()
                  .intersection(text)
                  .isNotEmpty)
            l.vendorId,
      };
      if (byLine.length == 1) vendor = b.vendor(byLine.single);
      if (vendor == null && byLine.isNotEmpty) {
        final projects = {
          for (final l in b.lines)
            if (byLine.contains(l.vendorId) &&
                words([l.item]).intersection(text).isNotEmpty)
              l.projectId,
        };
        if (projects.length == 1) lineProject = b.project(projects.single);
      }
    }
    final project = lineProject ?? _projectFor(b, text, vendor);
    final isBizCategory = t.category == businessCategory;
    // Food or travel on project work ("Lunch - IBM Wayfinder visit",
    // "Uber to the site") is a project expense, not a vendor payment.
    final named = _namedProject(b, text);
    if (t.type == TxnType.expense &&
        t.amount <= 500000 &&
        _isSpend(t, text) &&
        (named ?? project) != null &&
        (vendor != null || lineProject != null || named != null)) {
      final p = named ?? project!;
      out.add(
        TagSuggestion(
          t,
          BizTag(kind: BizTagKind.expense, projectId: p.id),
          'Food or travel for ${p.code}? A project expense',
        ),
      );
      continue;
    }
    // Money in that names a company billing for you: they passed it on.
    if (t.type == TxnType.income || t.type == TxnType.transfer) {
      final partner = b.partners.values
          .where((p) => words([p.company]).any(text.contains))
          .firstOrNull;
      if (partner != null && t.type == TxnType.income) {
        out.add(
          TagSuggestion(
            t,
            BizTag(
              kind: BizTagKind.release,
              company: partner.company,
              projectId: project?.id,
              tdsPct: partner.payoutTdsPct,
            ),
            'Money from ${partner.company}?',
          ),
        );
        continue;
      }
    }
    if (vendor == null && !isBizCategory && lineProject == null) continue;
    final incoming = t.type.isInflow;
    final BizTag guess;
    final String reason;
    if (incoming) {
      if (t.type == TxnType.gotBack || t.type == TxnType.borrowed) continue;
      guess = BizTag(
        kind: BizTagKind.receipt,
        projectId: project?.id,
        gstPct: project?.clientGstPct ?? 0,
        tdsPct: project?.tdsPct ?? 0,
      );
      reason = isBizCategory ? businessCategory : 'Mentions ${vendor!.name}';
    } else if (vendor != null) {
      final line = _lineFor(b, vendor, project);
      guess = BizTag(
        kind: BizTagKind.vendorPayment,
        projectId: project?.id ?? line?.projectId,
        vendorId: vendor.id,
        lineId: line?.id,
        gstPct: line == null || line.cost == 0
            ? 0
            : line.payable / line.cost - 1,
        tdsPct: vendor.defaultTdsPct,
      );
      reason = t.type == TxnType.lent
          ? 'Lent to ${vendor.name}, who is one of your vendors'
          : '${vendor.name} is one of your vendors';
    } else if (lineProject != null) {
      guess = BizTag(kind: BizTagKind.vendorPayment, projectId: lineProject.id);
      reason = 'Mentions work on ${lineProject.code}; which vendor?';
    } else {
      final name = _newVendorName(t.description, project);
      if (name != null) {
        out.add(
          TagSuggestion(
            t,
            BizTag(kind: BizTagKind.vendorPayment, projectId: project?.id),
            "Paid $name, who isn't a vendor yet",
            newVendor: name,
          ),
        );
        continue;
      }
      guess = BizTag(kind: BizTagKind.expense, projectId: project?.id);
      reason = businessCategory;
    }
    out.add(TagSuggestion(t, guess, reason));
  }
  out.sort((a, b) => b.txn.date.compareTo(a.txn.date));
  return out;
}

const _spendWords = {
  'lunch',
  'dinner',
  'breakfast',
  'food',
  'snacks',
  'snack',
  'tea',
  'coffee',
  'meal',
  'swiggy',
  'zomato',
  'uber',
  'ola',
  'rapido',
  'cab',
  'taxi',
  'auto',
  'travel',
  'flight',
  'train',
  'bus',
  'hotel',
  'stay',
  'fuel',
  'petrol',
  'diesel',
  'parking',
  'toll',
  'driver',
  'metro',
};

bool _isSpend(Txn t, Set<String> text) {
  if (text.any(_spendWords.contains)) return true;
  final c = normalizeName(t.category ?? '');
  return c.contains('food') ||
      c.contains('travel') ||
      c.contains('transport') ||
      c.contains('fuel') ||
      c.contains('eating');
}

/// A project named in the text by its name ("Wayfinder"), not just a
/// short code that could mean something else.
Project? _namedProject(BusinessBook b, Set<String> text) {
  final hits = [
    for (final p in b.projects)
      // Only projects under way (not quotes, not finished ones).
      if (p.status != ProjectStatus.lead &&
          p.status != ProjectStatus.completed &&
          p.status != ProjectStatus.cancelled)
        if (words([p.name]).any(text.contains)) p,
  ];
  return hits.length == 1 ? hits.single : null;
}

final _payWord = RegExp(
  r'\b(payment|paid|advance|salary|fee)\b',
  caseSensitive: false,
);

/// "PDS Jibin Payment" -> "Jibin": what's left once the project and the
/// payment words are taken out, when that looks like a name.
String? _newVendorName(String text, Project? p) {
  if (!_payWord.hasMatch(text)) return null;
  final skip = {...?(p == null ? null : projectWords(p)), ..._skip};
  final left = RegExp(r'[A-Za-z]{3,}')
      .allMatches(text)
      .map((m) => m[0]!)
      .where((w) => !skip.contains(w.toLowerCase()) && !_payWord.hasMatch(w))
      .where(
        (w) => !{'to', 'for', 'of', 'the', 'and'}.contains(w.toLowerCase()),
      )
      .toList();
  if (left.isEmpty || left.length > 2) return null;
  return left
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}

Project? _projectFor(BusinessBook b, Set<String> text, Vendor? vendor) {
  final named = b.projects
      .where((p) => projectWords(p).intersection(text).isNotEmpty)
      .toList();
  if (named.length == 1) return named.single;
  if (vendor == null) return null;
  final theirs =
      {
        for (final l in b.lines)
          if (l.vendorId == vendor.id && l.status == LineStatus.approved)
            l.projectId,
      }.where((id) {
        final p = b.project(id);
        return p != null &&
            p.status != ProjectStatus.completed &&
            p.status != ProjectStatus.cancelled;
      }).toList();
  if (named.isNotEmpty) {
    final both = named.where((p) => theirs.contains(p.id)).toList();
    if (both.length == 1) return both.single;
  }
  return theirs.length == 1 ? b.project(theirs.single) : null;
}

CostLine? _lineFor(BusinessBook b, Vendor v, Project? p) {
  final ls = b.lines
      .where(
        (l) =>
            l.vendorId == v.id &&
            l.status == LineStatus.approved &&
            (p == null || l.projectId == p.id),
      )
      .toList();
  return ls.length == 1 ? ls.single : null;
}

/// The business tag on a ledger entry, made from a record the business
/// side edited (a form on an account that's in your ledger).
BizTag tagFromRecord(Object r, {BizTag? was}) =>
    tagFor(r).copyWith(wasType: was?.wasType);

/// The record id a ledger entry has on the business side.
String recordIdOf(Txn t) => '$txnPrefix${t.id}';

// ----------------------------------------------------------------- changes

/// A ledger entry tagged as business money. Money lent to someone who is
/// really a vendor becomes a business expense; untagging puts it back.
Txn withBizTag(Txn t, BizTag tag) {
  final wasLent = t.type == TxnType.lent || t.type == TxnType.borrowed;
  final out = tag.kind != BizTagKind.receipt && tag.kind != BizTagKind.release;
  return t.copyWith(
    business: tag.copyWith(wasType: wasLent ? t.type : t.business?.wasType),
    type: wasLent ? (out ? TxnType.expense : TxnType.income) : t.type,
    category: t.category ?? businessCategory,
  );
}

/// The ledger entry as it was before it was tagged.
Txn withoutBizTag(Txn t) {
  final was = t.business?.wasType;
  return t.copyWith(clearBusiness: true, type: was ?? t.type);
}

/// What settling a group changes: the tracker's records go, the bank's
/// entries carry the tags. With [addMissing], what the tracker has and the
/// bank doesn't becomes one new tagged ledger entry (you approve it first).
class SettlePlan {
  SettlePlan(this.remove, this.tagged, this.added);
  final List<Object> remove;

  /// Remembered so a later import of the tracker doesn't bring them back.
  List<String> get settledKeys => [for (final r in remove) settledKey(r)];
  final List<Txn> tagged;
  final Txn? added;
}

SettlePlan planSettle(
  NectarBook book,
  SettleGroup g, {
  List<Txn>? use,
  bool addMissing = false,
  String Function()? newId,
}) {
  final bank = use ?? g.bank;
  final recs = [...g.records]..sort((a, b) => _dateOf(a).compareTo(_dateOf(b)));
  Object recordFor(Txn t) {
    // The record nearest in date, preferring the same amount.
    final same = recs.where((r) => _bankAmount(r) == t.amount).toList();
    final pool = same.isNotEmpty ? same : recs;
    return pool.reduce(
      (a, b) =>
          _dateOf(a).difference(t.date).inDays.abs() <=
              _dateOf(b).difference(t.date).inDays.abs()
          ? a
          : b,
    );
  }

  final tagged = [for (final t in bank) withBizTag(t, tagFor(recordFor(t)))];
  final gap = g.sheetTotal - bank.fold<Paise>(0, (a, t) => a + t.amount);
  Txn? added;
  if (addMissing && gap > 0) {
    final last = recs.last;
    final ledger = {
      for (final a in book.business.accounts)
        if (a.ledgerAccountId != null) a.id: a.ledgerAccountId!,
    };
    final acc =
        ledger[switch (last) {
          VendorPayment() => last.accountId,
          ClientReceipt() => last.accountId,
          ProjectExpense() => last.accountId,
          _ => '',
        }]!;
    final project = book.business.project(tagFor(last).projectId);
    added = withBizTag(
      Txn(
        id: newId?.call() ?? 'txn-settle-${g.key.hashCode.abs()}',
        date: _dateOf(last),
        type: last is ClientReceipt ? TxnType.income : TxnType.expense,
        amount: gap,
        accountId: acc,
        description: g.title,
        category: businessCategory,
        entity: project?.company,
        claim:
            last is ClientReceipt ||
                (project?.company ?? 'Personal') == 'Personal'
            ? Claim.none
            : Claim.toClaim,
        source: TxnSource.import,
      ),
      tagFor(last),
    );
  }
  return SettlePlan(g.records, tagged, added);
}

/// Applies a plan to the book in memory (the app saves through sync ops).
void applySettle(NectarBook book, SettlePlan p) {
  final b = book.business;
  b.ignoredLinks.addAll(p.settledKeys);
  for (final r in p.remove) {
    switch (r) {
      case VendorPayment():
        b.payments.removeWhere((x) => x.id == r.id);
      case ClientReceipt():
        b.receipts.removeWhere((x) => x.id == r.id);
      case ProjectExpense():
        b.expenses.removeWhere((x) => x.id == r.id);
    }
  }
  for (final t in p.tagged) {
    final i = book.txns.indexWhere((x) => x.id == t.id);
    if (i >= 0) book.txns[i] = t;
  }
  if (p.added != null) book.txns.add(p.added!);
}

/// Everything on the business side that needs you, worked out once.
class BizTodo {
  BizTodo._(this.groups, this.inbox, this.transfers);

  factory BizTodo.of(NectarBook book) {
    final groups = settleGroups(book);
    final moves = transferTodos(book);
    final busy = {
      for (final g in groups) ...g.bank.map((t) => t.id),
      for (final m in moves) ?m.match?.id,
    };
    return BizTodo._(groups, untaggedBusiness(book, exclude: busy), moves);
  }

  final List<SettleGroup> groups;

  /// Business transfers into or out of a ledger account, not in the ledger.
  final List<TransferTodo> transfers;

  /// Ledger entries that look like business and aren't tagged.
  final List<TagSuggestion> inbox;

  /// Bank entries add up to the tracker's: one tap each, or all at once.
  List<SettleGroup> get exact => [
    for (final g in groups)
      if (g.exact != null) g,
  ];

  /// The tracker and the bank disagree, shown once each.
  List<SettleGroup> get differing => [
    for (final g in groups)
      if (g.exact == null && !g.beforeLedger) g,
  ];

  int get count =>
      exact.length + differing.length + inbox.length + transfers.length;
}
