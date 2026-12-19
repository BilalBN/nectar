// Companies that bill clients for you (Antcep): what they hold for you,
// what they keep, and where each rupee is on its way to you.
import '../book.dart';
import '../model.dart';
import '../money.dart';
import 'effective.dart';
import 'figures.dart';
import 'model.dart';

/// Where a project's profit ends up once everything is paid.
class CashSplit {
  CashSplit({
    required this.profit,
    required this.fee,
    required this.clientTds,
    required this.gstHeld,
    required this.payoutTds,
  });

  /// Price less vendor cost and your own expenses.
  final Paise profit;

  /// What the billing partner keeps. Never yours.
  final Paise fee;

  /// TDS the client cuts: with the government, under the PAN of whoever
  /// was paid. Comes back when that PAN files.
  final Paise clientTds;

  /// GST credit on vendor bills the partner holds until their return
  /// settles.
  final Paise gstHeld;

  /// TDS the partner cuts when paying you. Comes back when you file.
  final Paise payoutTds;

  /// What reaches your hands.
  Paise get inHand => profit - fee - clientTds - gstHeld - payoutTds;

  /// What comes back later (TDS refunds, GST credit released).
  Paise get later => clientTds + gstHeld + payoutTds;
}

/// The split for one project, when it's done and fully paid both ways.
CashSplit cashSplit(BusinessBook b, ProjectFigures f) {
  final terms = b.partnerFor(f.project.company);
  final fee = terms == null ? 0 : f.project.fee.of(f.selling);
  final gstHeld = terms != null && terms.holdsGst
      ? b.lines
            .where(
              (l) =>
                  l.projectId == f.project.id &&
                  l.status == LineStatus.approved,
            )
            .fold<Paise>(0, (a, l) => a + l.payable - l.cost)
      : 0;
  final release = f.netMargin - fee - f.clientTdsAtEnd - gstHeld;
  final payoutTds = terms == null || release <= 0
      ? 0
      : roundRupee(release * terms.payoutTdsPct);
  return CashSplit(
    profit: f.netMargin,
    fee: fee,
    clientTds: f.clientTdsAtEnd,
    gstHeld: gstHeld,
    payoutTds: payoutTds,
  );
}

/// GST on a project once it's done.
class GstSplit {
  const GstSplit({required this.charged, required this.credit});

  /// GST added to the client's bills.
  final Paise charged;

  /// GST on vendor bills you can claim back.
  final Paise credit;

  /// What goes to the government.
  Paise get net => charged - credit;
}

GstSplit gstSplit(ProjectFigures f) => GstSplit(
  charged: f.clientGstAtEnd,
  credit: f.payable - f.cost - f.unrecoverableGst,
);

enum LineKind { received, vendor, expense, released, putIn }

/// One movement through the partner's account.
class PartnerLine {
  PartnerLine({
    required this.date,
    required this.kind,
    required this.what,
    this.project,
    this.moneyIn = 0,
    this.moneyOut = 0,
    this.tds = 0,
    this.gst = 0,
  });
  final DateTime date;
  final LineKind kind;
  final String what;
  final String? project;
  final Paise moneyIn, moneyOut;

  /// Received: TDS the client cut. Vendor: TDS held from the vendor.
  /// Released: TDS cut when paying you.
  final Paise tds;

  /// Received: GST in it. Vendor: GST on their bill.
  final Paise gst;
}

/// A project the partner billed, in the statement.
class StatementProject {
  StatementProject(this.figures, this.fee, this.feeSoFar);
  final ProjectFigures figures;

  /// Agreed in full, and the part for what's been collected so far.
  final Paise fee, feeSoFar;
}

/// Everything between you and a billing partner, to send them.
class PartnerStatement {
  PartnerStatement({
    required this.company,
    required this.terms,
    required this.accounts,
    required this.lines,
    required this.projects,
  });
  final String company;
  final PartnerTerms terms;
  final List<BizAccount> accounts;
  final List<PartnerLine> lines;
  final List<StatementProject> projects;

  Paise _sum(LineKind k, Paise Function(PartnerLine) f) =>
      lines.where((l) => l.kind == k).fold(0, (a, l) => a + f(l));

  /// From clients, into their account (after the client's TDS).
  Paise get received => _sum(LineKind.received, (l) => l.moneyIn);
  Paise get clientTds => _sum(LineKind.received, (l) => l.tds);
  Paise get gstCollected => _sum(LineKind.received, (l) => l.gst);

  /// Paid to vendors (what left the account) and the TDS held from them.
  Paise get paidVendors => _sum(LineKind.vendor, (l) => l.moneyOut);
  Paise get vendorTds => _sum(LineKind.vendor, (l) => l.tds);
  Paise get vendorGst => _sum(LineKind.vendor, (l) => l.gst);
  Paise get expenses => _sum(LineKind.expense, (l) => l.moneyOut);

  /// Paid to you, and the TDS they cut on it.
  Paise get released => _sum(LineKind.released, (l) => l.moneyOut);
  Paise get releasedTds => _sum(LineKind.released, (l) => l.tds);

  /// Money you put into their account.
  Paise get putIn => _sum(LineKind.putIn, (l) => l.moneyIn);

  Paise get feeSoFar => projects.fold(0, (a, p) => a + p.feeSoFar);
  Paise get feeAgreed => projects.fold(0, (a, p) => a + p.fee);

  /// GST they pay the government: collected less the credit on vendor
  /// bills.
  Paise get gstToPay => gstCollected - vendorGst;

  /// What they hold for you now.
  Paise get balance =>
      received +
      putIn -
      paidVendors -
      vendorTds -
      expenses -
      gstToPay -
      feeSoFar -
      released -
      releasedTds;

  /// The part they can pay you now (GST credit waits for their return).
  Paise get availableNow => balance - (terms.holdsGst ? vendorGst : 0);
}

/// Builds the statement for [company] from the business side.
PartnerStatement partnerStatement(NectarBook book, String company) {
  final eb = effectiveBusiness(book);
  final f = BusinessFigures.of(eb);
  final terms = eb.partnerFor(company) ?? PartnerTerms(company: company);
  final mine = partnerAccountId(eb, company);
  final n = normalizeName(company);
  final ids = {
    mine,
    for (final a in eb.accounts)
      if (a.ledgerAccountId == null &&
          a.ownership != Ownership.own &&
          (normalizeName(a.name).contains(n) ||
              normalizeName(a.holder ?? '').contains(n)))
        a.id,
  };
  String? code(String? pid) => eb.project(pid)?.code;
  final lines = <PartnerLine>[];
  for (final r in eb.receipts) {
    if (!ids.contains(r.accountId)) continue;
    lines.add(
      PartnerLine(
        date: r.date,
        kind: LineKind.received,
        what: [
          eb.project(r.projectId)?.client ?? 'Client',
          if (r.description.isNotEmpty) r.description,
          ?r.invoiceNo,
        ].join(' · '),
        project: code(r.projectId),
        moneyIn: r.amount,
        tds: r.tds,
        gst: r.gst,
      ),
    );
  }
  for (final p in eb.payments) {
    if (!ids.contains(p.accountId)) continue;
    lines.add(
      PartnerLine(
        date: p.date,
        kind: LineKind.vendor,
        what: [
          eb.vendor(p.vendorId)?.name ?? 'Vendor',
          ?eb.line(p.lineId)?.item,
        ].join(' · '),
        project: code(p.projectId),
        moneyOut: p.net,
        tds: p.tds,
        gst: p.gst,
      ),
    );
  }
  for (final e in eb.expenses) {
    if (!ids.contains(e.accountId)) continue;
    lines.add(
      PartnerLine(
        date: e.date,
        kind: LineKind.expense,
        what: e.item,
        project: code(e.projectId),
        moneyOut: e.amount,
      ),
    );
  }
  final byId = {for (final t in book.txns) '$txnPrefix${t.id}': t};
  for (final t in eb.transfers) {
    final out = ids.contains(t.fromId), into = ids.contains(t.toId);
    if (out == into) continue;
    if (out) {
      // Released to you. A release you tagged knows its TDS; one from the
      // tracker is taken at the partner's usual rate.
      final tag = byId[t.id]?.business;
      final pct = tag?.kind == BizTagKind.release
          ? tag!.tdsPct
          : terms.payoutTdsPct;
      final gross = pct <= 0 || pct >= 1
          ? t.amount
          : roundRupee(t.amount / (1 - pct));
      lines.add(
        PartnerLine(
          date: t.date,
          kind: LineKind.released,
          what:
              'Paid to you · ${eb.account(t.toId)?.name ?? ''}'
              '${t.notes == null ? '' : ' · ${t.notes}'}',
          project: code(t.projectId),
          moneyOut: t.amount,
          tds: gross - t.amount,
        ),
      );
    } else {
      lines.add(
        PartnerLine(
          date: t.date,
          kind: LineKind.putIn,
          what: 'From you · ${eb.account(t.fromId)?.name ?? ''}',
          project: code(t.projectId),
          moneyIn: t.amount,
        ),
      );
    }
  }
  lines.sort((a, b) => a.date.compareTo(b.date));

  final projects = <StatementProject>[];
  for (final pf in f.projects.values) {
    if (normalizeName(pf.project.company ?? '') != n) continue;
    final fee = pf.project.fee.of(pf.selling);
    // The fee follows the money: the share of the price collected so far.
    final collectedBase = eb.receipts
        .where((r) => r.projectId == pf.project.id)
        .fold<Paise>(0, (a, r) => a + r.invoiceBase);
    final share = pf.selling <= 0
        ? 0.0
        : (collectedBase / pf.selling).clamp(0.0, 1.0);
    projects.add(StatementProject(pf, fee, roundRupee(fee * share)));
  }
  return PartnerStatement(
    company: company,
    terms: terms,
    accounts: [
      for (final a in eb.accounts)
        if (ids.contains(a.id)) a,
    ],
    lines: lines,
    projects: projects,
  );
}
