import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'forms.dart';
import 'inbox.dart';

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key, required this.state});
  final AppState state;
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

Widget stageChip(ProjectStage st) => switch (st) {
  ProjectStage.estimate => Chip2.quiet(st.label),
  ProjectStage.approved => Chip2.info(st.label),
  ProjectStage.invoiced => Chip2.warn(st.label),
  ProjectStage.paid || ProjectStage.done => Chip2.good(st.label),
  ProjectStage.cancelled => Chip2.quiet(st.label),
};

class _ProjectsPageState extends State<ProjectsPage> {
  String? company;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final open = s.bizBook.project(s.openProjectId);
    if (open != null) return ProjectDetail(state: s, project: open);

    final f = s.biz;
    final stage = s.bizStage;
    final count = <ProjectStage, int>{};
    for (final p in f.projects.values) {
      final st = f.stageOf(p.project.id);
      count[st] = (count[st] ?? 0) + 1;
    }
    final list = f.projects.values.where((p) {
      return (stage == null || f.stageOf(p.project.id) == stage) &&
          (company == null ||
              normalizeName(p.project.company ?? '') ==
                  normalizeName(company!));
    }).toList();
    final narrow = isNarrow(context);

    return ListView(
      padding: EdgeInsets.all(narrow ? 16 : 24),
      children: [
        PageHeader(
          'Projects',
          subtitle: '${list.length} shown',
          actions: [
            FilledButton.icon(
              key: const Key('newProject'),
              onPressed: () => showProjectEditor(context, s),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New project'),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('All'),
              selected: stage == null,
              onSelected: (_) => s.goBiz(BizSection.projects),
            ),
            for (final st in [...ProjectStage.flow, ProjectStage.cancelled])
              if ((count[st] ?? 0) > 0)
                ChoiceChip(
                  key: Key('stage-${st.name}'),
                  label: Text('${st.label} ${count[st]}'),
                  selected: stage == st,
                  onSelected: (_) => s.goBiz(BizSection.projects, stage: st),
                ),
            const SizedBox(width: 8),
            for (final c in s.bizCompanies)
              FilterChip(
                label: Text(c),
                tooltip: 'Done by $c',
                selected: company == c,
                onSelected: (on) => setState(() => company = on ? c : null),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (list.isEmpty)
          const EmptyNote('No projects here.')
        else if (narrow)
          for (final p in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  onTap: () => s.goBiz(
                    BizSection.projects,
                    project: p.project.id,
                    keepStage: true,
                  ),
                  title: Text('${p.project.code} · ${p.project.name}'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Chip2.entity(p.project.company),
                        stageChip(f.stageOf(p.project.id)),
                        if (p.clientBalance > 100)
                          Chip2.warn('Owes ${moneyShort(p.clientBalance)}'),
                      ],
                    ),
                  ),
                  trailing: Text(
                    money(p.selling),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            )
        else
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: BizTable(
              columns: const [
                'Project',
                'Done by',
                'Stage',
                'Selling',
                'Margin',
                'Client owes',
                'Vendors owed',
                'Client payment',
              ],
              numeric: const {3, 4, 5, 6},
              flex: const [5, 2, 3, 3, 3, 3, 3, 3],
              onTap: (i) => s.goBiz(
                BizSection.projects,
                project: list[i].project.id,
                keepStage: true,
              ),
              rows: [
                for (final p in list)
                  [
                    Text(
                      '${p.project.code} · ${p.project.name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    Chip2.entity(p.project.company ?? '-'),
                    stageChip(f.stageOf(p.project.id)),
                    MoneyText(p.selling),
                    Text(p.selling == 0 ? '-' : pct(p.marginPct)),
                    MoneyText(p.clientBalance),
                    MoneyText(p.vendorBalance),
                    payStatusChip(p.payStatus),
                  ],
              ],
            ),
          ),
      ],
    );
  }
}

class ProjectDetail extends StatefulWidget {
  const ProjectDetail({super.key, required this.state, required this.project});
  final AppState state;
  final Project project;

  @override
  State<ProjectDetail> createState() => _ProjectDetailState();
}

class _ProjectDetailState extends State<ProjectDetail> {
  var showDropped = false;
  AppState get state => widget.state;
  Project get project => widget.project;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final b = s.bizBook;
    final f = s.biz.projects[project.id]!;
    final stage = s.biz.stageOf(project.id);
    final all = b.lines.where((l) => l.projectId == project.id).toList();
    // Dropped lines stay out of the way unless asked for.
    final dropped = all.where((l) => l.status == LineStatus.dropped).length;
    final lines = showDropped
        ? all
        : all.where((l) => l.status != LineStatus.dropped).toList();
    final receipts = b.receipts.where((r) => r.projectId == project.id).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final pays = b.payments.where((p) => p.projectId == project.id).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final expenses = b.expenses.where((e) => e.projectId == project.id).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final docs = b.documents.where((d) => d.projectId == project.id).toList();
    String acc(String id) => b.account(id)?.name ?? '?';
    String ven(String id) => b.vendor(id)?.name ?? '?';

    Widget section(
      String title,
      Widget table, {
      String? add,
      VoidCallback? onAdd,
      bool empty = false,
    }) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SectionTitle(
                title,
                trailing: add == null
                    ? null
                    : TextButton.icon(
                        onPressed: onAdd,
                        icon: const Icon(Icons.add, size: 16),
                        label: Text(add),
                      ),
              ),
            ),
            if (empty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: EmptyNote('Nothing yet.'),
              )
            else
              table,
          ],
        ),
      ),
    );

    return ListView(
      padding: EdgeInsets.all(isNarrow(context) ? 16 : 24),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('backToProjects'),
            onPressed: () => s.goBiz(BizSection.projects),
            icon: const Icon(Icons.arrow_back, size: 16),
            label: const Text('Projects'),
          ),
        ),
        PageHeader(
          '${project.code} · ${project.name}',
          subtitle: [
            if (project.client != null) 'for ${project.client}',
            if (project.start != null) 'from ${fullDate(project.start!)}',
            if (project.end != null) 'to ${fullDate(project.end!)}',
            'GST ${pct(project.clientGstPct)} · TDS ${pct(project.tdsPct)}',
          ].join(' · '),
          actions: [
            OutlinedButton(
              key: const Key('editProject'),
              onPressed: () => showProjectEditor(context, s, project: project),
              child: const Text('Edit'),
            ),
          ],
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            muted('Done by', size: 12),
            Chip2.entity(project.company ?? 'not set'),
            if (project.client != null) ...[
              const SizedBox(width: 6),
              muted('Client', size: 12),
              Chip2.quiet(project.client!),
            ],
          ],
        ),
        const SizedBox(height: 14),
        _StageStrip(stage: stage),
        const SizedBox(height: 12),
        _NextStep(state: s, project: project, stage: stage),
        if (project.paymentFlow != null) ...[
          const SizedBox(height: 8),
          muted('Money flow: ${project.paymentFlow}', size: 13),
        ],
        const SizedBox(height: 16),
        TileGrid(
          tiles: [
            StatTile(
              key: const Key('projPrice'),
              label: f.selling == 0 ? 'Estimate (your price)' : 'Price',
              value: money(f.selling == 0 ? f.pendingScope : f.selling),
              amount: f.selling == 0 ? f.pendingScope : f.selling,
              footnote: Text(
                f.selling == 0
                    ? 'Not approved yet'
                    : 'Client pays ${money(f.expected)} with GST',
              ),
            ),
            StatTile(
              key: const Key('projCollected'),
              label: 'Collected',
              value: money(f.received),
              amount: f.received,
              warn: f.clientBalance > 100,
              footnote: Text(
                f.clientBalance > 100
                    ? '${money(f.clientBalance)} still to come'
                    : 'All in',
              ),
            ),
            StatTile(
              key: const Key('projPaidOut'),
              label: 'Paid out',
              value: money(f.paidVendors + f.expenses),
              amount: f.paidVendors + f.expenses,
              footnote: Text(
                f.vendorBalance > 0
                    ? '${money(f.vendorBalance)} still to pay vendors'
                    : 'Vendors paid',
              ),
            ),
            StatTile(
              key: const Key('projProfit'),
              label: 'Profit',
              value: money(f.netMargin),
              amount: f.netMargin,
              footnote: Text('Cash so far ${money(f.cashProfit)}'),
            ),
          ],
        ),
        ..._tagCards(context, s),
        section(
          stage == ProjectStage.estimate ? 'Estimate' : 'Work and vendors',
          empty: lines.isEmpty,
          add: 'Line',
          onAdd: () => showLineEditor(context, s, projectId: project.id),
          Column(
            children: [
              for (final l in lines)
                _LineRow(
                  state: s,
                  line: l,
                  estimate: stage == ProjectStage.estimate,
                  onTap: () => showLineEditor(
                    context,
                    s,
                    projectId: project.id,
                    line: l,
                  ),
                ),
            ],
          ),
        ),
        if (dropped > 0)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() => showDropped = !showDropped),
              child: Text(
                showDropped
                    ? 'Hide dropped lines'
                    : 'Show $dropped dropped lines',
              ),
            ),
          ),
        section(
          'Timeline',
          empty:
              receipts.isEmpty &&
              pays.isEmpty &&
              expenses.isEmpty &&
              docs.isEmpty,
          Column(
            children: [
              for (final e in _timeline(receipts, pays, expenses, docs))
                _event(context, s, e, acc, ven),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: () =>
                    showReceiptEditor(context, s, projectId: project.id),
                icon: const Icon(Icons.call_received, size: 16),
                label: const Text('Money in'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    showPaymentEditor(context, s, projectId: project.id),
                icon: const Icon(Icons.call_made, size: 16),
                label: const Text('Pay a vendor'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    showExpenseEditor(context, s, projectId: project.id),
                icon: const Icon(Icons.receipt_outlined, size: 16),
                label: const Text('Expense'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    showDocEditor(context, s, projectId: project.id),
                icon: const Icon(Icons.description_outlined, size: 16),
                label: const Text('Document'),
              ),
            ],
          ),
        ),
        if (project.clientGstPct > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Client pays = (price + billable expenses) + '
              '${pct(project.clientGstPct)} GST - ${pct(project.tdsPct)} TDS.',
              style: const TextStyle(fontSize: 12, color: NColors.muted),
            ),
          ),
      ],
    );
  }

  /// Untagged ledger entries that look like they belong to this project.
  List<Widget> _tagCards(BuildContext context, AppState s) {
    final mine = s.bizTodo.inbox
        .where((x) => x.guess.projectId == project.id)
        .toList();
    final settle = s.bizTodo.groups
        .where(
          (g) =>
              !g.beforeLedger &&
              g.records.any(
                (r) => switch (r) {
                  VendorPayment() => r.projectId == project.id,
                  ClientReceipt() => r.projectId == project.id,
                  ProjectExpense() => r.projectId == project.id,
                  _ => false,
                },
              ),
        )
        .length;
    if (mine.isEmpty && settle == 0) return const [];
    return [
      const SizedBox(height: 16),
      for (final x in mine)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Panel(
            key: Key('tagCard-${x.txn.id}'),
            color: NColors.bizTint,
            borderColor: NColors.bizTint,
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                const Icon(Icons.sell_outlined, size: 18, color: NColors.biz),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tag this payment? ${shortDate(x.txn.date)} · '
                        '${x.txn.description} · ${moneyExact(x.txn.amount)}',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      muted(x.reason),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => s.notBusiness(x.txn.id),
                  child: const Text('No'),
                ),
                FilledButton.tonal(
                  onPressed: () => openTagEditor(
                    context,
                    s,
                    x.txn,
                    guess: x.guess,
                    newVendor: x.newVendor,
                  ),
                  child: const Text('Tag'),
                ),
              ],
            ),
          ),
        ),
      if (settle > 0)
        Panel(
          color: NColors.warnTint,
          borderColor: NColors.warnBorder,
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$settle tracker ${settle == 1 ? 'record matches' : 'records match'} '
                  'entries in your bank. Settle them so each payment is kept once.',
                  style: const TextStyle(color: NColors.warn),
                ),
              ),
              TextButton(
                onPressed: () => s.goBiz(BizSection.toTag),
                child: const Text('Open'),
              ),
            ],
          ),
        ),
    ];
  }
}

/// Estimate → Approved → Invoiced → Paid → Done.
class _StageStrip extends StatelessWidget {
  const _StageStrip({required this.stage});
  final ProjectStage stage;

  @override
  Widget build(BuildContext context) {
    if (stage == ProjectStage.cancelled) {
      return const Align(
        alignment: Alignment.centerLeft,
        child: Chip2.quiet('Cancelled'),
      );
    }
    final at = ProjectStage.flow.indexOf(stage);
    final n = ProjectStage.flow.length;
    Widget line(bool on, bool show) => Expanded(
      child: Container(
        height: 2,
        color: !show
            ? Colors.transparent
            : on
            ? NColors.accent
            : NColors.border,
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < n; i++)
          Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    line(i <= at, i > 0),
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < at
                            ? NColors.accent
                            : i == at
                            ? NColors.accentTint
                            : NColors.surface,
                        border: Border.all(
                          color: i <= at ? NColors.accent : NColors.border,
                          width: i == at ? 2 : 1,
                        ),
                      ),
                      child: i < at
                          ? const Icon(
                              Icons.check,
                              size: 14,
                              color: Colors.white,
                            )
                          : null,
                    ),
                    line(i < at, i < n - 1),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  ProjectStage.flow[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: i == at ? FontWeight.w600 : null,
                    color: i <= at ? NColors.ink : NColors.muted,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The one thing to do next on a project.
class _NextStep extends StatelessWidget {
  const _NextStep({
    required this.state,
    required this.project,
    required this.stage,
  });
  final AppState state;
  final Project project;
  final ProjectStage stage;

  Future<void> _approve(BuildContext context) async {
    final po = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Client approved the estimate'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Every quoted line becomes approved and the project moves to '
              'Confirmed. Lines you don\'t want can be set to Dropped first.',
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('poNumber'),
              controller: po,
              decoration: const InputDecoration(
                labelText: 'PO number (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirmApprove'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await state.approveEstimate(project.id, poNumber: po.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    final id = project.id;
    final hasLines = s.bizBook.lines.any((l) => l.projectId == id);
    final (String text, List<Widget> buttons) = switch (stage) {
      ProjectStage.estimate => (
        hasLines
            ? 'When the client says yes, mark the estimate approved.'
            : 'Add the estimate: one line per item, with the vendor\'s cost '
                  'and your price.',
        [
          OutlinedButton.icon(
            onPressed: () => showLineEditor(context, s, projectId: id),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Estimate line'),
          ),
          if (hasLines)
            FilledButton(
              key: const Key('approveEstimate'),
              onPressed: () => _approve(context),
              child: const Text('Client approved'),
            ),
        ],
      ),
      ProjectStage.approved => (
        'Invoice the client and note the invoice number here.',
        [
          FilledButton(
            key: const Key('addInvoice'),
            onPressed: () =>
                showDocEditor(context, s, projectId: id, type: DocType.invoice),
            child: const Text('Invoice sent'),
          ),
          OutlinedButton(
            onPressed: () => showReceiptEditor(context, s, projectId: id),
            child: const Text('Money in'),
          ),
        ],
      ),
      ProjectStage.invoiced => (
        'Record what the client pays, and pay vendors as work is done.',
        [
          FilledButton(
            onPressed: () => showReceiptEditor(context, s, projectId: id),
            child: const Text('Money in'),
          ),
          OutlinedButton(
            onPressed: () => showPaymentEditor(context, s, projectId: id),
            child: const Text('Pay vendor'),
          ),
        ],
      ),
      ProjectStage.paid => (
        'The client has paid in full. Settle the vendors, then mark it done.',
        [
          OutlinedButton(
            onPressed: () => showPaymentEditor(context, s, projectId: id),
            child: const Text('Pay vendor'),
          ),
          FilledButton(
            onPressed: () =>
                s.saveBiz(project.copyWith(status: ProjectStatus.completed)),
            child: const Text('Mark done'),
          ),
        ],
      ),
      ProjectStage.done || ProjectStage.cancelled => ('', const <Widget>[]),
    };
    if (text.isEmpty) return const SizedBox.shrink();
    return Panel(
      color: NColors.accentTint,
      borderColor: NColors.accentTint,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.arrow_forward, size: 18, color: NColors.accent),
              const SizedBox(width: 8),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Text(
                    text,
                    style: const TextStyle(color: NColors.accentDark),
                  ),
                ),
              ),
            ],
          ),
          Wrap(spacing: 8, runSpacing: 8, children: buttons),
        ],
      ),
    );
  }
}

/// One thing that happened on a project, for the timeline.
typedef _Event = (DateTime, Object);

List<_Event> _timeline(
  List<ClientReceipt> receipts,
  List<VendorPayment> pays,
  List<ProjectExpense> expenses,
  List<BizDocument> docs,
) {
  final out = <_Event>[
    for (final r in receipts) (r.date, r),
    for (final p in pays) (p.date, p),
    for (final e in expenses) (e.date, e),
    for (final d in docs)
      if (d.date != null) (d.date!, d),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  return [
    ...out,
    for (final d in docs)
      if (d.date == null) (DateTime.utc(1900), d),
  ];
}

Widget _event(
  BuildContext context,
  AppState s,
  _Event e,
  String Function(String) acc,
  String Function(String) ven,
) {
  final (date, r) = e;
  final b = s.bizBook;
  final (
    IconData icon,
    Color color,
    String title,
    String detail,
    Paise? amt,
    VoidCallback onTap,
  ) = switch (r) {
    ClientReceipt() => (
      Icons.call_received,
      NColors.accent,
      'Client paid${r.description.isEmpty ? '' : ' · ${r.description}'}',
      [acc(r.accountId), ?r.invoiceNo].join(' · '),
      r.amount,
      () => showReceiptEditor(context, s, receipt: r),
    ),
    VendorPayment() => (
      Icons.call_made,
      NColors.ink,
      'Paid ${ven(r.vendorId)}${b.line(r.lineId) == null ? '' : ' · ${b.line(r.lineId)!.item}'}',
      [
        acc(r.accountId),
        if (r.tds > 0) 'TDS held ${moneyExact(r.tds)}',
      ].join(' · '),
      r.net,
      () => showPaymentEditor(context, s, payment: r),
    ),
    ProjectExpense() => (
      Icons.receipt_outlined,
      NColors.ink,
      r.item,
      [
        acc(r.accountId),
        ?r.category,
        if (r.billable) 'billed to client',
      ].join(' · '),
      r.amount,
      () => showExpenseEditor(context, s, expense: r),
    ),
    BizDocument() => (
      Icons.description_outlined,
      NColors.muted,
      '${r.type.label} ${r.number}',
      [
        if (r.dueDate != null) 'due ${shortDate(r.dueDate!)}',
        if (r.vendorId != null) ven(r.vendorId!),
      ].join(' · '),
      r.amount,
      () => showDocEditor(context, s, doc: r, projectId: r.projectId),
    ),
    _ => (Icons.circle, NColors.muted, '', '', null, () {}),
  };
  final inLedger = switch (r) {
    ClientReceipt() => txnIdOf(r.id) != null,
    VendorPayment() => txnIdOf(r.id) != null,
    ProjectExpense() => txnIdOf(r.id) != null,
    _ => false,
  };
  final owner = switch (r) {
    ClientReceipt() => ownerKeyFor('breceipt', r.id),
    VendorPayment() => ownerKeyFor('bpay', r.id),
    ProjectExpense() => ownerKeyFor('bexpense', r.id),
    BizDocument() => ownerKeyFor('bdoc', r.id),
    _ => '',
  };
  final files = s.book!.attachments.where((a) => a.owner == owner).length;
  return InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 54,
            child: Text(
              date.year == 1900 ? '' : shortDate(date),
              style: const TextStyle(fontSize: 12, color: NColors.muted),
            ),
          ),
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                    if (files > 0) ...[
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.attach_file,
                        size: 14,
                        color: NColors.muted,
                      ),
                      if (files > 1)
                        Text(
                          '$files',
                          style: const TextStyle(
                            fontSize: 11,
                            color: NColors.muted,
                          ),
                        ),
                    ],
                  ],
                ),
                if (detail.isNotEmpty || inLedger)
                  Text(
                    [
                      if (inLedger) 'In your ledger',
                      if (detail.isNotEmpty) detail,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: NColors.muted),
                  ),
              ],
            ),
          ),
          if (amt != null)
            Text(
              moneyExact(amt),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: r is ClientReceipt ? NColors.accent : null,
              ),
            ),
        ],
      ),
    ),
  );
}

/// A work line: who does it, and how much of it is paid.
class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.state,
    required this.line,
    required this.estimate,
    required this.onTap,
  });
  final AppState state;
  final CostLine line;
  final bool estimate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lf = state.biz.lines[line.id]!;
    final payable = line.payable;
    final share = payable <= 0 ? 0.0 : (lf.paid / payable).clamp(0.0, 1.0);
    final vendor = state.bizBook.vendor(line.vendorId)?.name ?? '?';
    return InkWell(
      key: Key('line-${line.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    line.item,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  money(line.selling),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                lineStatusChip(line.status),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$vendor · cost ${money(line.cost)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: NColors.muted),
                  ),
                ),
              ],
            ),
            if (!estimate && line.status == LineStatus.approved) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: share,
                        minHeight: 5,
                        backgroundColor: NColors.rule,
                        color: share >= 1 ? NColors.accent : NColors.biz,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    flex: 2,
                    child: Text(
                      'paid ${money(lf.paid)} of ${money(payable)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 12,
                        color: NColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
