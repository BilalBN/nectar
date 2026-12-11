// The business side: projects, the vendors who do the work, what each line
// costs and sells for, money in from clients, money out to vendors, and the
// accounts it passes through (yours, a company's, or someone else's).
import '../model.dart';
import '../money.dart';

/// The sheet works in whole rupees: ROUND(x, 0).
Paise roundRupee(num paise) => ((paise / 100).round()) * 100;

Paise pctOf(Paise base, double pct) => roundRupee(base * pct);

enum ProjectStatus {
  lead('Lead / Proposal'),
  confirmed('Confirmed'),
  inProgress('In Progress'),
  onHold('On Hold'),
  delivered('Delivered'),
  completed('Completed'),
  cancelled('Cancelled');

  const ProjectStatus(this.label);
  final String label;

  bool get isActive => this == confirmed || this == inProgress;

  static ProjectStatus? parse(String? s) => s == null
      ? null
      : values
            .where((v) => normalizeName(v.label) == normalizeName(s))
            .firstOrNull;
}

/// Where a vendor's quoted line stands. Only approved lines count in totals.
enum LineStatus {
  quoted('Quoted'),
  approved('Approved'),
  deferred('Deferred'),
  dropped('Dropped');

  const LineStatus(this.label);
  final String label;

  static LineStatus? parse(String? s) => s == null
      ? null
      : values
            .where((v) => normalizeName(v.label) == normalizeName(s))
            .firstOrNull;
}

enum DocType {
  quote('Quote'),
  po('Purchase order'),
  pi('Proforma invoice'),
  invoice('Invoice'),
  vendorQuote('Vendor quote'),
  vendorInvoice('Vendor invoice');

  const DocType(this.label);
  final String label;
}

/// What a billing partner (Antcep) keeps from a project.
enum FeeKind { none, fixed, percent }

class PartnerFee {
  const PartnerFee.none() : kind = FeeKind.none, amount = 0, pct = 0;
  const PartnerFee.fixed(this.amount) : kind = FeeKind.fixed, pct = 0;
  const PartnerFee.percent(this.pct) : kind = FeeKind.percent, amount = 0;
  final FeeKind kind;
  final Paise amount;

  /// Of the project price (before GST), e.g. 0.05.
  final double pct;

  Paise of(Paise price) => switch (kind) {
    FeeKind.none => 0,
    FeeKind.fixed => amount,
    FeeKind.percent => roundRupee(price * pct),
  };

  String get label => switch (kind) {
    FeeKind.none => 'No fee',
    FeeKind.fixed => 'Fixed',
    FeeKind.percent =>
      '${(pct * 100).toStringAsFixed(pct * 100 % 1 == 0 ? 0 : 1)}%',
  };
}

/// A company that bills clients for you and passes the money on (Antcep).
class PartnerTerms {
  const PartnerTerms({
    required this.company,
    this.payoutTdsPct = 0.10,
    this.holdsGst = true,
  });
  final String company;

  /// TDS they cut when they pay you (it comes back when you file).
  final double payoutTdsPct;

  /// They keep the GST credit on vendor bills until their return settles.
  final bool holdsGst;
}

class Project {
  Project({
    required this.id,
    required this.code,
    required this.name,
    this.company,
    this.client,
    this.status = ProjectStatus.lead,
    this.start,
    this.end,
    this.clientGstPct = 0,
    this.tdsPct = 0,
    this.paymentFlow,
    this.fee = const PartnerFee.none(),
  });

  final String id;

  /// What the billing partner keeps (only matters when "Done by" is a
  /// company that bills for you).
  final PartnerFee fee;

  /// Short code you use, e.g. "HCL-001".
  final String code;
  final String name;

  /// Which of your companies it's for (C4B, Gridnova, Antcep, Personal).
  final String? company;
  final String? client;
  final ProjectStatus status;
  final DateTime? start, end;

  /// GST added to the client's bill and TDS the client deducts (0.18, 0.1).
  final double clientGstPct;
  final double tdsPct;

  /// "Client pays Antcep, then moved to the vendors".
  final String? paymentFlow;

  Project copyWith({
    String? code,
    String? name,
    String? company,
    String? client,
    ProjectStatus? status,
    DateTime? start,
    DateTime? end,
    double? clientGstPct,
    double? tdsPct,
    String? paymentFlow,
    PartnerFee? fee,
  }) => Project(
    id: id,
    fee: fee ?? this.fee,
    code: code ?? this.code,
    name: name ?? this.name,
    company: company ?? this.company,
    client: client ?? this.client,
    status: status ?? this.status,
    start: start ?? this.start,
    end: end ?? this.end,
    clientGstPct: clientGstPct ?? this.clientGstPct,
    tdsPct: tdsPct ?? this.tdsPct,
    paymentFlow: paymentFlow ?? this.paymentFlow,
  );
}

class Vendor {
  Vendor({
    required this.id,
    required this.name,
    this.type,
    this.services,
    this.contact,
    this.paymentDetails,
    this.notes,
    this.defaultTdsPct = 0,
    this.tdsSection,
  });

  final String id;
  final String name;

  /// Company, Agency, Freelancer.
  final String? type;
  final String? services;
  final String? contact;
  final String? paymentDetails;
  final String? notes;
  final double defaultTdsPct;
  final String? tdsSection;
}

/// One line a vendor quoted for a project.
class CostLine {
  CostLine({
    required this.id,
    required this.projectId,
    required this.item,
    required this.vendorId,
    this.work,
    this.quoteRef,
    this.status = LineStatus.quoted,
    this.cost = 0,
    this.vendorGstPct = 0,
    this.markupPct,
    this.sellingOverride,
    this.notes,
  });

  final String id;
  final String projectId;
  final String item;
  final String vendorId;
  final String? work;
  final String? quoteRef;
  final LineStatus status;

  /// What the vendor charges, before GST.
  final Paise cost;
  final double vendorGstPct;

  /// Your markup on the cost (0.4 = 40%), unless you set the price yourself.
  final double? markupPct;
  final Paise? sellingOverride;
  final String? notes;

  /// What you sell this line for.
  Paise get selling =>
      sellingOverride ?? roundRupee(cost * (1 + (markupPct ?? 0)));
  Paise get margin => selling - cost;

  /// What you owe the vendor, with their GST.
  Paise get payable => roundRupee(cost * (1 + vendorGstPct));

  CostLine copyWith({
    String? id,
    String? item,
    String? vendorId,
    String? work,
    String? quoteRef,
    LineStatus? status,
    Paise? cost,
    double? vendorGstPct,
    double? markupPct,
    Paise? sellingOverride,
    bool clearOverride = false,
    String? notes,
  }) => CostLine(
    id: id ?? this.id,
    projectId: projectId,
    item: item ?? this.item,
    vendorId: vendorId ?? this.vendorId,
    work: work ?? this.work,
    quoteRef: quoteRef ?? this.quoteRef,
    status: status ?? this.status,
    cost: cost ?? this.cost,
    vendorGstPct: vendorGstPct ?? this.vendorGstPct,
    markupPct: markupPct ?? this.markupPct,
    sellingOverride: clearOverride
        ? null
        : sellingOverride ?? this.sellingOverride,
    notes: notes ?? this.notes,
  );
}

/// An account business money passes through: yours, a company's, or a
/// friend's that a client paid into.
class BizAccount {
  BizAccount({
    required this.id,
    required this.name,
    this.holder,
    this.ownership = Ownership.own,
    this.usedFor,
    this.bank,
    this.last4,
    this.ledgerAccountId,
  });

  final String id;
  final String name;
  final String? holder;
  final Ownership ownership;

  /// Personal, C4B, Antcep...
  final String? usedFor;
  final String? bank;
  final String? last4;

  /// The same account in your personal ledger (HDFC, IndusInd...). Money
  /// through it is then counted once, in the ledger, and linked here.
  final String? ledgerAccountId;

  bool get isThirdParty => ownership == Ownership.thirdParty;

  BizAccount copyWith({String? ledgerAccountId, bool clearLedger = false}) =>
      BizAccount(
        id: id,
        name: name,
        holder: holder,
        ownership: ownership,
        usedFor: usedFor,
        bank: bank,
        last4: last4,
        ledgerAccountId: clearLedger
            ? null
            : ledgerAccountId ?? this.ledgerAccountId,
      );
}

/// Money in from a client.
class ClientReceipt {
  ClientReceipt({
    required this.id,
    required this.projectId,
    required this.date,
    required this.amount,
    required this.accountId,
    this.description = '',
    this.invoiceNo,
    this.mode,
    this.notes,
    Paise? invoiceBase,
    this.gstPct = 0,
    this.tdsPct = 0,
    this.ledgerTxnIds = const [],
  }) : invoiceBase = invoiceBase ?? amount;

  final String id;
  final String projectId;
  final DateTime date;

  /// What actually arrived in the bank.
  final Paise amount;
  final String accountId;
  final String description;
  final String? invoiceNo;
  final String? mode;
  final String? notes;

  /// The invoice this payment is for: base, GST added, TDS the client kept.
  final Paise invoiceBase;
  final double gstPct;
  final double tdsPct;

  /// Personal-ledger entries for this money (when it landed in your own
  /// account).
  final List<String> ledgerTxnIds;

  Paise get gst => pctOf(invoiceBase, gstPct);
  Paise get invoiceTotal => invoiceBase + gst;
  Paise get tds => pctOf(invoiceBase, tdsPct);
  Paise get netExpected => invoiceTotal - tds;
  Paise get variance => amount - netExpected;

  ClientReceipt copyWith({
    List<String>? ledgerTxnIds,
    String? id,
    String? accountId,
  }) => ClientReceipt(
    id: id ?? this.id,
    projectId: projectId,
    date: date,
    amount: amount,
    accountId: accountId ?? this.accountId,
    description: description,
    invoiceNo: invoiceNo,
    mode: mode,
    notes: notes,
    invoiceBase: invoiceBase,
    gstPct: gstPct,
    tdsPct: tdsPct,
    ledgerTxnIds: ledgerTxnIds ?? this.ledgerTxnIds,
  );
}

/// Money out to a vendor for a line (a milestone or a share of it).
class VendorPayment {
  VendorPayment({
    required this.id,
    required this.projectId,
    required this.date,
    required this.vendorId,
    required this.base,
    required this.accountId,
    this.lineId,
    this.milestone,
    this.gstPct = 0,
    this.tdsPct = 0,
    this.vendorInvoiceNo,
    this.notes,
    this.ledgerTxnIds = const [],
  });

  final String id;

  /// Null for an advance: paid before the work was tied to a project.
  final String? projectId;
  final DateTime date;
  final String vendorId;

  /// The cost line it pays for.
  final String? lineId;
  final String? milestone;

  /// The amount before GST and TDS.
  final Paise base;
  final double gstPct;
  final double tdsPct;
  final String accountId;
  final String? vendorInvoiceNo;
  final String? notes;
  final List<String> ledgerTxnIds;

  Paise get gst => pctOf(base, gstPct);
  Paise get gross => base + gst;
  Paise get tds => pctOf(base, tdsPct);

  /// What left the bank.
  Paise get net => gross - tds;

  /// The same payment against another cost line.
  VendorPayment withLine(String? lineId) => VendorPayment(
    id: id,
    projectId: projectId,
    date: date,
    vendorId: vendorId,
    base: base,
    accountId: accountId,
    lineId: lineId,
    milestone: milestone,
    gstPct: gstPct,
    tdsPct: tdsPct,
    vendorInvoiceNo: vendorInvoiceNo,
    notes: notes,
    ledgerTxnIds: ledgerTxnIds,
  );

  VendorPayment copyWith({
    List<String>? ledgerTxnIds,
    String? id,
    String? accountId,
  }) => VendorPayment(
    id: id ?? this.id,
    projectId: projectId,
    date: date,
    vendorId: vendorId,
    base: base,
    accountId: accountId ?? this.accountId,
    lineId: lineId,
    milestone: milestone,
    gstPct: gstPct,
    tdsPct: tdsPct,
    vendorInvoiceNo: vendorInvoiceNo,
    notes: notes,
    ledgerTxnIds: ledgerTxnIds ?? this.ledgerTxnIds,
  );
}

/// Money moved between business accounts ("Sreelekshmi forwarded it to
/// Nisakka").
class BizTransfer {
  BizTransfer({
    required this.id,
    required this.date,
    required this.fromId,
    required this.toId,
    required this.amount,
    this.projectId,
    this.notes,
    this.ledgerTxnIds = const [],
  });

  final String id;
  final DateTime date;
  final String fromId, toId;
  final Paise amount;
  final String? projectId;
  final String? notes;
  final List<String> ledgerTxnIds;

  BizTransfer copyWith({List<String>? ledgerTxnIds, String? id}) => BizTransfer(
    id: id ?? this.id,
    date: date,
    fromId: fromId,
    toId: toId,
    amount: amount,
    projectId: projectId,
    notes: notes,
    ledgerTxnIds: ledgerTxnIds ?? this.ledgerTxnIds,
  );
}

/// A project cost that isn't a vendor bill: travel, software, printing.
class ProjectExpense {
  ProjectExpense({
    required this.id,
    required this.projectId,
    required this.date,
    required this.item,
    required this.amount,
    required this.accountId,
    this.category,
    this.billable = false,
    this.paidBy,
    this.reimbursed = false,
    this.notes,
    this.ledgerTxnIds = const [],
  });

  final String id;
  final String projectId;
  final DateTime date;
  final String item;
  final String? category;
  final Paise amount;

  /// Billed on to the client (added to what they pay).
  final bool billable;
  final String accountId;
  final String? paidBy;
  final bool reimbursed;
  final String? notes;
  final List<String> ledgerTxnIds;

  ProjectExpense copyWith({
    List<String>? ledgerTxnIds,
    String? id,
    String? accountId,
  }) => ProjectExpense(
    id: id ?? this.id,
    projectId: projectId,
    date: date,
    item: item,
    category: category,
    amount: amount,
    billable: billable,
    accountId: accountId ?? this.accountId,
    paidBy: paidBy,
    reimbursed: reimbursed,
    notes: notes,
    ledgerTxnIds: ledgerTxnIds ?? this.ledgerTxnIds,
  );
}

/// A quote, PO, PI or invoice you track by number. Made outside Nectar.
class BizDocument {
  BizDocument({
    required this.id,
    required this.projectId,
    required this.type,
    required this.number,
    this.date,
    this.amount,
    this.vendorId,
    this.notes,
    this.dueDate,
  });

  final String id;
  final String projectId;
  final DocType type;
  final String number;
  final DateTime? date;

  /// For your invoice: when the client should have paid by.
  final DateTime? dueDate;
  final Paise? amount;
  final String? vendorId;
  final String? notes;
}

const defaultExpenseCategories = [
  'Travel',
  'Food & Stay',
  'Local Transport',
  'Courier / Logistics',
  'Software / Subscription',
  'Hardware / Equipment',
  'Printing',
  'Site & Installation',
  'Marketing',
  'Bank / Payment Charges',
  'Team (non-vendor)',
  'Misc',
];

/// Everything on the business side, kept inside the book.
class BusinessBook {
  BusinessBook({
    List<Project>? projects,
    List<Vendor>? vendors,
    List<CostLine>? lines,
    List<BizAccount>? accounts,
    List<ClientReceipt>? receipts,
    List<VendorPayment>? payments,
    List<BizTransfer>? transfers,
    List<ProjectExpense>? expenses,
    List<BizDocument>? documents,
    Set<String>? gstRegistered,
    List<String>? expenseCategories,
    Set<String>? ignoredLinks,
    Set<String>? tdsDeposited,
    Map<String, PartnerTerms>? partners,
  }) : ignoredLinks = ignoredLinks ?? {},
       partners = partners ?? {},
       tdsDeposited = tdsDeposited ?? {},
       projects = projects ?? [],
       vendors = vendors ?? [],
       lines = lines ?? [],
       accounts = accounts ?? [],
       receipts = receipts ?? [],
       payments = payments ?? [],
       transfers = transfers ?? [],
       expenses = expenses ?? [],
       documents = documents ?? [],
       gstRegistered = gstRegistered ?? {},
       expenseCategories = expenseCategories ?? [...defaultExpenseCategories];

  final List<Project> projects;
  final List<Vendor> vendors;
  final List<CostLine> lines;
  final List<BizAccount> accounts;
  final List<ClientReceipt> receipts;
  final List<VendorPayment> payments;
  final List<BizTransfer> transfers;
  final List<ProjectExpense> expenses;
  final List<BizDocument> documents;

  /// Companies registered for GST: GST on their vendor bills comes back as
  /// input credit. For the others it's a real cost.
  final Set<String> gstRegistered;
  final List<String> expenseCategories;

  /// Ledger-link suggestions you dismissed (business keys or txn ids), so
  /// they don't keep coming back.
  final Set<String> ignoredLinks;

  /// Months ("2026-10") whose vendor TDS you've deposited with the
  /// government.
  final Set<String> tdsDeposited;

  /// Companies that bill clients for you, by name (normalised).
  final Map<String, PartnerTerms> partners;

  PartnerTerms? partnerFor(String? company) =>
      company == null ? null : partners[normalizeName(company)];

  bool get isEmpty => projects.isEmpty && vendors.isEmpty && accounts.isEmpty;

  Project? project(String? id) => projects.where((p) => p.id == id).firstOrNull;
  Vendor? vendor(String? id) => vendors.where((v) => v.id == id).firstOrNull;
  CostLine? line(String? id) => lines.where((l) => l.id == id).firstOrNull;
  BizAccount? account(String? id) =>
      accounts.where((a) => a.id == id).firstOrNull;

  bool isGstRegistered(String? company) =>
      company != null &&
      gstRegistered.any((c) => normalizeName(c) == normalizeName(company));
}
