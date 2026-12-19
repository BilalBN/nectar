// Every figure the Business Project Tracker sheet calculates, worked out the
// same way so the two always agree. Column letters in the comments are the
// sheet's.
import '../model.dart';
import '../money.dart';
import 'model.dart';

class LineFigures {
  LineFigures(this.line, this.paid, this.payments, this.lastPaid);
  final CostLine line;

  /// Gross paid against this line (with GST, before TDS). Costs!N.
  final Paise paid;
  final int payments;
  final DateTime? lastPaid;

  bool get approved => line.status == LineStatus.approved;

  /// Costs!Q, only for approved lines.
  Paise? get balance => approved ? line.payable - paid : null;

  /// Costs!R.
  String get vendorStatus {
    if (!approved) return '-';
    if (balance! <= 100) return 'Paid';
    return paid > 0 ? 'Partial' : 'Unpaid';
  }
}

enum ClientPayStatus {
  noPrice('No price yet'),
  fullyPaid('Fully Paid'),
  partlyPaid('Partially Paid'),
  awaiting('Awaiting Payment');

  const ClientPayStatus(this.label);
  final String label;
}

class ProjectFigures {
  ProjectFigures({
    required this.project,
    required this.cost,
    required this.selling,
    required this.expected,
    required this.received,
    required this.payable,
    required this.paidVendors,
    required this.pendingScope,
    required this.expenses,
    required this.billableExpenses,
    required this.unrecoverableGst,
    required this.gstCollected,
    required this.tdsByClient,
    required this.vendorTds,
    required this.vendorGst,
    required this.vendorNet,
  });

  final Project project;

  /// K, L: approved lines only.
  final Paise cost, selling;

  /// O: selling plus billable expenses, with client GST, less their TDS.
  final Paise expected;

  /// P.
  final Paise received;

  /// R, S: approved lines only.
  final Paise payable, paidVendors;

  /// V: Quoted + Deferred lines at selling price.
  final Paise pendingScope;

  /// W, X.
  final Paise expenses, billableExpenses;

  /// AC: vendor GST you can't claim back (company not GST registered).
  final Paise unrecoverableGst;

  /// AA, AB.
  final Paise gstCollected, tdsByClient;

  /// AD, AE, AF: from vendor payments.
  final Paise vendorTds, vendorGst, vendorNet;

  Paise get margin => selling - cost; // M
  double get marginPct => selling == 0 ? 0 : margin / selling; // N
  Paise get clientBalance => expected - received; // Q
  Paise get vendorBalance => payable - paidVendors; // T
  Paise get netMargin =>
      margin - (expenses - billableExpenses) - unrecoverableGst; // Y
  double get netMarginPct {
    final base = selling + billableExpenses;
    return base == 0 ? 0 : netMargin / base; // Z
  }

  Paise get cashProfit => received - vendorNet - expenses; // AG

  /// Your own expenses on the project (not billed to the client).
  Paise get ownExpenses => expenses - billableExpenses;

  /// The part of the price, with billable expenses, the client is taxed on.
  Paise get _taxBase => selling + billableExpenses;

  /// TDS the client will have cut once they've paid in full. It sits with
  /// the government under the PAN of whoever received the money.
  Paise get clientTdsAtEnd => (_taxBase * project.tdsPct).round();

  /// TDS the client is still to cut on what they haven't paid yet.
  Paise get clientTdsToCome =>
      (clientTdsAtEnd - tdsByClient).clamp(0, clientTdsAtEnd);

  /// GST you'll have charged the client once they've paid in full.
  Paise get clientGstAtEnd => (_taxBase * project.clientGstPct).round();

  /// What reaches your accounts when the project is done: the profit less
  /// the client's TDS (which comes back later as a tax credit).
  Paise get inBankAtEnd => netMargin - clientTdsAtEnd;

  ClientPayStatus get payStatus {
    // U
    if (expected == 0) return ClientPayStatus.noPrice;
    if (clientBalance <= 100) return ClientPayStatus.fullyPaid;
    if (received > 0) return ClientPayStatus.partlyPaid;
    return ClientPayStatus.awaiting;
  }
}

/// Where a project is, in the order work happens.
enum ProjectStage {
  estimate('Estimate'),
  approved('Approved'),
  invoiced('Invoiced'),
  paid('Paid'),
  done('Done'),
  cancelled('Cancelled');

  const ProjectStage(this.label);
  final String label;

  /// The steps shown on a project, in order.
  static const flow = [estimate, approved, invoiced, paid, done];
}

/// TDS you cut from vendors in a month, due to the government by the 7th of
/// the next month (30 April for March).
class TdsDue {
  TdsDue(this.month, this.amount, {this.payments = const []});
  final DateTime month;
  final Paise amount;

  /// The vendor payments it was cut from.
  final List<VendorPayment> payments;

  /// "2026-10": how a deposited month is remembered.
  String get key => '${month.year}-${month.month.toString().padLeft(2, '0')}';
  bool isOverdue(DateTime today) => today.isAfter(dueBy);
  DateTime get dueBy => month.month == 3
      ? DateTime.utc(month.year, 4, 30)
      : DateTime.utc(month.year, month.month + 1, 7);
}

class VendorFigures {
  VendorFigures(
    this.vendor,
    this.approvedLines,
    this.cost,
    this.payable,
    this.paid, {
    this.advances = 0,
  });
  final Vendor vendor;
  final int approvedLines;
  final Paise cost, payable;

  /// Paid against all of this vendor's lines, approved or not.
  final Paise paid;

  /// Paid to them but not yet tied to a line (gross).
  final Paise advances;
  Paise get balance => payable - paid - advances;
}

class BizAccountFigures {
  BizAccountFigures(
    this.account,
    this.received,
    this.transfersIn,
    this.transfersOut,
    this.paidOut,
  );
  final BizAccount account;
  final Paise received, transfersIn, transfersOut;

  /// Vendor payments (net) plus expenses paid from this account.
  final Paise paidOut;

  Paise get tracked => received + transfersIn - transfersOut - paidOut;

  /// Project money sitting in someone else's account.
  Paise get heldByThirdParty => account.isThirdParty ? tracked : 0;
}

class CompanyFigures {
  CompanyFigures(this.company, this.projects);
  final String company;
  final List<ProjectFigures> projects;

  Paise _sum(Paise Function(ProjectFigures) f) =>
      projects.fold(0, (a, p) => a + f(p));

  int get count => projects.length;
  Paise get selling => _sum((p) => p.selling);
  Paise get cost => _sum((p) => p.cost);
  Paise get margin => _sum((p) => p.margin);
  double get marginPct => selling == 0 ? 0 : margin / selling;
  Paise get received => _sum((p) => p.received);
  Paise get clientBalance => _sum((p) => p.clientBalance);
  Paise get vendorBalance => _sum((p) => p.vendorBalance);
  Paise get expenses => _sum((p) => p.expenses);
  Paise get netMargin => _sum((p) => p.netMargin);

  /// Tax Position, by entity.
  Paise get gstCollected => _sum((p) => p.gstCollected);
  Paise get vendorGst => _sum((p) => p.vendorGst);
  Paise get unrecoverableGst => _sum((p) => p.unrecoverableGst);
  Paise get vendorTds => _sum((p) => p.vendorTds);
  Paise get tdsByClient => _sum((p) => p.tdsByClient);
  Paise get paidVendors => _sum((p) => p.paidVendors);
}

class ExpenseCategoryFigures {
  ExpenseCategoryFigures(this.category, this.total, this.billable);
  final String category;
  final Paise total, billable;
  Paise get ownCost => total - billable;
}

class TdsHolder {
  TdsHolder(this.account, this.tds);
  final BizAccount account;
  final Paise tds;

  /// The client's TDS sits against the holder's PAN. You can claim it only
  /// if the account is yours or your company's.
  bool get claimable => tds != 0 && !account.isThirdParty;
}

/// All of it at once. Cheap enough to rebuild on every change.
class BusinessFigures {
  BusinessFigures._(this.book);

  final BusinessBook book;
  final Map<String, LineFigures> lines = {};
  final Map<String, ProjectFigures> projects = {};
  final Map<String, VendorFigures> vendors = {};
  final Map<String, BizAccountFigures> accounts = {};

  factory BusinessFigures.of(BusinessBook b) {
    final f = BusinessFigures._(b);

    for (final l in b.lines) {
      final pays = b.payments.where((p) => p.lineId == l.id).toList();
      DateTime? last;
      for (final p in pays) {
        if (last == null || p.date.isAfter(last)) last = p.date;
      }
      f.lines[l.id] = LineFigures(
        l,
        pays.fold(0, (a, p) => a + p.gross),
        pays.length,
        last,
      );
    }

    for (final p in b.projects) {
      final ls = b.lines.where((l) => l.projectId == p.id).toList();
      final approved = ls.where((l) => l.status == LineStatus.approved);
      final cost = approved.fold<Paise>(0, (a, l) => a + l.cost);
      final selling = approved.fold<Paise>(0, (a, l) => a + l.selling);
      final payable = approved.fold<Paise>(0, (a, l) => a + l.payable);
      final paid = approved.fold<Paise>(0, (a, l) => a + f.lines[l.id]!.paid);
      final pending = ls
          .where(
            (l) =>
                l.status == LineStatus.quoted ||
                l.status == LineStatus.deferred,
          )
          .fold<Paise>(0, (a, l) => a + l.selling);
      final ex = b.expenses.where((e) => e.projectId == p.id);
      final expenses = ex.fold<Paise>(0, (a, e) => a + e.amount);
      final billable = ex
          .where((e) => e.billable)
          .fold<Paise>(0, (a, e) => a + e.amount);
      final base = selling + billable;
      final expected = roundRupee(
        base * (1 + p.clientGstPct) - base * p.tdsPct,
      );
      final rs = b.receipts.where((r) => r.projectId == p.id);
      final vp = b.payments.where((v) => v.projectId == p.id);
      f.projects[p.id] = ProjectFigures(
        project: p,
        cost: cost,
        selling: selling,
        expected: expected,
        received: rs.fold(0, (a, r) => a + r.amount),
        payable: payable,
        paidVendors: paid,
        pendingScope: pending,
        expenses: expenses,
        billableExpenses: billable,
        unrecoverableGst: b.isGstRegistered(p.company) ? 0 : payable - cost,
        gstCollected: rs.fold(0, (a, r) => a + r.gst),
        tdsByClient: rs.fold(0, (a, r) => a + r.tds),
        vendorTds: vp.fold(0, (a, v) => a + v.tds),
        vendorGst: vp.fold(0, (a, v) => a + v.gst),
        vendorNet: vp.fold(0, (a, v) => a + v.net),
      );
    }

    for (final v in b.vendors) {
      final ls = b.lines.where((l) => l.vendorId == v.id);
      final approved = ls.where((l) => l.status == LineStatus.approved);
      f.vendors[v.id] = VendorFigures(
        v,
        approved.length,
        approved.fold(0, (a, l) => a + l.cost),
        approved.fold(0, (a, l) => a + l.payable),
        ls.fold(0, (a, l) => a + f.lines[l.id]!.paid),
        advances: b.payments
            .where(
              (p) =>
                  p.vendorId == v.id &&
                  (p.lineId == null || b.line(p.lineId) == null),
            )
            .fold(0, (a, p) => a + p.gross),
      );
    }

    for (final a in b.accounts) {
      Paise sumWhere<T>(
        Iterable<T> xs,
        bool Function(T) test,
        Paise Function(T) v,
      ) => xs.where(test).fold(0, (s, x) => s + v(x));
      f.accounts[a.id] = BizAccountFigures(
        a,
        sumWhere(b.receipts, (r) => r.accountId == a.id, (r) => r.amount),
        sumWhere(b.transfers, (t) => t.toId == a.id, (t) => t.amount),
        sumWhere(b.transfers, (t) => t.fromId == a.id, (t) => t.amount),
        sumWhere(b.payments, (p) => p.accountId == a.id, (p) => p.net) +
            sumWhere(b.expenses, (e) => e.accountId == a.id, (e) => e.amount),
      );
    }
    return f;
  }

  Iterable<ProjectFigures> get _all => projects.values;

  ProjectStage stageOf(String projectId) {
    final f = projects[projectId]!;
    final p = f.project;
    if (p.status == ProjectStatus.cancelled) return ProjectStage.cancelled;
    if (p.status == ProjectStatus.completed) return ProjectStage.done;
    if (f.expected > 0 && f.payStatus == ClientPayStatus.fullyPaid) {
      return ProjectStage.paid;
    }
    final invoiced =
        f.received > 0 ||
        book.documents.any(
          (d) => d.projectId == projectId && d.type == DocType.invoice,
        );
    if (invoiced) return ProjectStage.invoiced;
    if (f.selling > 0 || p.status.isActive) return ProjectStage.approved;
    return ProjectStage.estimate;
  }

  /// Money at each stage: estimates at your price, approved work at its
  /// price, invoiced work at what the client still owes, paid at what came
  /// in.
  Map<ProjectStage, (int, Paise)> get pipeline {
    final out = <ProjectStage, (int, Paise)>{};
    for (final p in _all) {
      final st = stageOf(p.project.id);
      final v = switch (st) {
        ProjectStage.estimate => p.pendingScope,
        ProjectStage.approved => p.expected,
        ProjectStage.invoiced => p.clientBalance,
        ProjectStage.paid || ProjectStage.done => p.received,
        ProjectStage.cancelled => 0,
      };
      final (n, sum) = out[st] ?? (0, 0);
      out[st] = (n + 1, sum + v);
    }
    return out;
  }

  /// Your invoices past their due date while the client still owes money.
  List<(BizDocument, ProjectFigures)> overdueInvoices(DateTime today) => [
    for (final d in book.documents)
      if (d.type == DocType.invoice &&
          d.dueDate != null &&
          d.dueDate!.isBefore(today) &&
          (projects[d.projectId]?.clientBalance ?? 0) > 100)
        (d, projects[d.projectId]!),
  ];

  /// Vendor TDS by the month you paid, oldest first.
  List<TdsDue> get vendorTdsDue {
    final by = <DateTime, List<VendorPayment>>{};
    for (final v in book.payments) {
      if (v.tds == 0) continue;
      (by[DateTime.utc(v.date.year, v.date.month)] ??= []).add(v);
    }
    final months = by.keys.toList()..sort();
    return [
      for (final m in months)
        TdsDue(
          m,
          by[m]!.fold(0, (a, p) => a + p.tds),
          payments: by[m]!..sort((a, b) => a.date.compareTo(b.date)),
        ),
    ];
  }

  /// Months of vendor TDS not deposited yet.
  List<TdsDue> get vendorTdsOpen => [
    for (final d in vendorTdsDue)
      if (!book.tdsDeposited.contains(d.key)) d,
  ];

  /// Vendor TDS cut and not deposited yet.
  Paise get vendorTdsUndeposited =>
      vendorTdsOpen.fold(0, (a, d) => a + d.amount);

  Paise get clientTdsAtEnd => _sum((p) => p.clientTdsAtEnd);
  Paise get clientTdsToCome => _sum((p) => p.clientTdsToCome);
  Paise get inBankAtEnd => _sum((p) => p.inBankAtEnd);

  /// What you'd keep once tax settles: cash from projects, less the TDS
  /// you owe for vendors and the GST you owe, plus the TDS clients cut that
  /// comes back to you.
  Paise keepAfterTax(List<String> companies) =>
      cashProfit - tdsHeld - netGst(companies) + tdsClaimable;
  Paise _sum(Paise Function(ProjectFigures) g) =>
      _all.fold(0, (a, p) => a + g(p));

  // Dashboard headline.
  int get activeProjects => _all.where((p) => p.project.status.isActive).length;
  int get completedProjects =>
      _all.where((p) => p.project.status == ProjectStatus.completed).length;
  Paise get selling => _sum((p) => p.selling);
  Paise get cost => _sum((p) => p.cost);
  Paise get margin => _sum((p) => p.margin);
  double get marginPct => selling == 0 ? 0 : margin / selling;
  Paise get expected => _sum((p) => p.expected);
  Paise get clientsOwe => _sum((p) => p.clientBalance);
  Paise get vendorsOwed => _sum((p) => p.vendorBalance);
  Paise get payable => _sum((p) => p.payable);
  Paise get paidVendorsGross => _sum((p) => p.paidVendors);
  Paise get pendingScope => _sum((p) => p.pendingScope);
  Paise get expenses => _sum((p) => p.expenses);
  Paise get billableExpenses => _sum((p) => p.billableExpenses);
  Paise get received => _sum((p) => p.received);
  Paise get paidVendorsNet => _sum((p) => p.vendorNet);
  Paise get cashProfit => _sum((p) => p.cashProfit);
  Paise get netMargin => _sum((p) => p.netMargin);
  Paise get tdsWithGovernment => _sum((p) => p.tdsByClient);
  Paise get tdsHeld => _sum((p) => p.vendorTds);
  Paise get heldByThirdParties =>
      accounts.values.fold(0, (a, x) => a + x.heldByThirdParty);

  /// Companies in the order you listed them, then any others projects use.
  List<CompanyFigures> byCompany(List<String> companies) {
    final names = [...companies];
    for (final p in book.projects) {
      final c = p.company;
      if (c != null &&
          c.trim().isNotEmpty &&
          !names.any((n) => normalizeName(n) == normalizeName(c))) {
        names.add(c);
      }
    }
    return [
      for (final c in names)
        CompanyFigures(c, [
          for (final p in _all)
            if (p.project.company != null &&
                normalizeName(p.project.company!) == normalizeName(c))
              p,
        ]),
    ];
  }

  /// Tax Position: net GST = collected - input credit (only when the
  /// company is GST registered).
  Paise netGst(List<String> companies) => byCompany(companies).fold(
    0,
    (a, c) =>
        a +
        c.gstCollected -
        (book.isGstRegistered(c.company) ? c.vendorGst : 0),
  );

  Paise unrecoverableGst(List<String> companies) =>
      byCompany(companies).fold(0, (a, c) => a + c.unrecoverableGst);

  List<TdsHolder> get clientTdsByHolder => [
    for (final a in book.accounts)
      TdsHolder(
        a,
        book.receipts
            .where((r) => r.accountId == a.id)
            .fold(0, (s, r) => s + r.tds),
      ),
  ];

  Paise get tdsClaimable =>
      clientTdsByHolder.where((h) => h.claimable).fold(0, (a, h) => a + h.tds);
  Paise get tdsCreditedToOthers => clientTdsByHolder
      .where((h) => h.tds != 0 && h.account.isThirdParty)
      .fold(0, (a, h) => a + h.tds);

  List<ExpenseCategoryFigures> get expensesByCategory {
    final cats = [...book.expenseCategories];
    for (final e in book.expenses) {
      final c = e.category ?? 'Misc';
      if (!cats.contains(c)) cats.add(c);
    }
    return [
      for (final c in cats)
        ExpenseCategoryFigures(
          c,
          book.expenses
              .where((e) => (e.category ?? 'Misc') == c)
              .fold(0, (a, e) => a + e.amount),
          book.expenses
              .where((e) => (e.category ?? 'Misc') == c && e.billable)
              .fold(0, (a, e) => a + e.amount),
        ),
    ];
  }
}
