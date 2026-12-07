import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'forms.dart';

enum _Filter { active, all, leads, done }

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key, required this.state});
  final AppState state;
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  _Filter filter = _Filter.all;
  String? company;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final open = s.book!.business.project(s.openProjectId);
    if (open != null) return ProjectDetail(state: s, project: open);

    final f = s.biz;
    final list = f.projects.values.where((p) {
      final st = p.project.status;
      final keep = switch (filter) {
        _Filter.all => true,
        _Filter.active => st.isActive,
        _Filter.leads => st == ProjectStatus.lead || st == ProjectStatus.onHold,
        _Filter.done =>
          st == ProjectStatus.completed ||
              st == ProjectStatus.delivered ||
              st == ProjectStatus.cancelled,
      };
      return keep &&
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
            for (final (v, l) in const [
              (_Filter.all, 'All'),
              (_Filter.active, 'Active'),
              (_Filter.leads, 'Leads and on hold'),
              (_Filter.done, 'Done or cancelled'),
            ])
              ChoiceChip(
                label: Text(l),
                selected: filter == v,
                onSelected: (_) => setState(() => filter = v),
              ),
            const SizedBox(width: 8),
            for (final c in s.bizCompanies)
              FilterChip(
                label: Text(c),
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
                  onTap: () =>
                      s.goBiz(BizSection.projects, project: p.project.id),
                  title: Text('${p.project.code} · ${p.project.name}'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Chip2.entity(p.project.company),
                        projectStatusChip(p.project.status),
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
                'Company',
                'Status',
                'Selling',
                'Margin',
                'Client owes',
                'Vendors owed',
                'Client payment',
              ],
              numeric: const {3, 4, 5, 6},
              flex: const [5, 2, 3, 3, 3, 3, 3, 3],
              onTap: (i) =>
                  s.goBiz(BizSection.projects, project: list[i].project.id),
              rows: [
                for (final p in list)
                  [
                    Text(
                      '${p.project.code} · ${p.project.name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    Chip2.entity(p.project.company ?? '-'),
                    projectStatusChip(p.project.status),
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
    final b = s.book!.business;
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
          children: [
            Chip2.entity(project.company ?? 'No company'),
            if (project.client != null) Chip2.quiet(project.client!),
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
              label: f.selling == 0 ? 'Estimate (your price)' : 'Price agreed',
              value: money(f.selling == 0 ? f.pendingScope : f.selling),
              footnote: Text(
                f.selling == 0
                    ? 'Not approved yet'
                    : 'Vendors cost ${money(f.cost)} · margin ${pct(f.marginPct)}',
              ),
            ),
            StatTile(
              label: 'To collect from client',
              value: money(f.clientBalance),
              warn: f.clientBalance > 100,
              footnote: Text(
                'Got ${money(f.received)} of ${money(f.expected)}',
              ),
            ),
            StatTile(
              label: 'To pay vendors',
              value: money(f.vendorBalance),
              footnote: Text(
                'Paid ${money(f.paidVendors)} of ${money(f.payable)}',
              ),
            ),
            StatTile(
              label: 'Profit after expenses',
              value: money(f.netMargin),
              footnote: Text('Cash so far ${money(f.cashProfit)}'),
            ),
          ],
        ),
        section(
          stage == ProjectStage.estimate ? 'Estimate' : 'Work and vendors',
          empty: lines.isEmpty,
          add: 'Line',
          onAdd: () => showLineEditor(context, s, projectId: project.id),
          isNarrow(context)
              ? Column(
                  children: [
                    for (final l in lines)
                      InkWell(
                        onTap: () => showLineEditor(
                          context,
                          s,
                          projectId: project.id,
                          line: l,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l.item,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        lineStatusChip(l.status),
                                        Text(
                                          ven(l.vendorId),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: NColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    money(l.selling),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    switch (s.biz.lines[l.id]!.balance) {
                                      final owe? when owe > 0 =>
                                        'owe ${money(owe)}',
                                      _ => 'cost ${money(l.cost)}',
                                    },
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: NColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                )
              : BizTable(
                  columns: const [
                    'Item',
                    'Vendor',
                    'Status',
                    'Cost',
                    'Selling',
                    'Payable',
                    'Paid',
                    'Left',
                  ],
                  numeric: const {3, 4, 5, 6, 7},
                  flex: const [4, 3, 3, 3, 3, 3, 3, 3],
                  onTap: (i) => showLineEditor(
                    context,
                    s,
                    projectId: project.id,
                    line: lines[i],
                  ),
                  rows: [
                    for (final l in lines)
                      [
                        Text(l.item, overflow: TextOverflow.ellipsis),
                        Text(ven(l.vendorId), overflow: TextOverflow.ellipsis),
                        lineStatusChip(l.status),
                        MoneyText(l.cost),
                        MoneyText(l.selling),
                        MoneyText(l.payable),
                        MoneyText(s.biz.lines[l.id]!.paid),
                        Text(
                          s.biz.lines[l.id]!.balance == null
                              ? '-'
                              : money(s.biz.lines[l.id]!.balance!),
                        ),
                      ],
                  ],
                  total: stage == ProjectStage.estimate
                      ? [
                          const Text('Estimate total'),
                          const Text(''),
                          const Text(''),
                          MoneyText(lines.fold(0, (a, l) => a + l.cost)),
                          MoneyText(lines.fold(0, (a, l) => a + l.selling)),
                          MoneyText(lines.fold(0, (a, l) => a + l.payable)),
                          const Text(''),
                          const Text(''),
                        ]
                      : [
                          const Text('Approved'),
                          const Text(''),
                          const Text(''),
                          MoneyText(f.cost),
                          MoneyText(f.selling),
                          MoneyText(f.payable),
                          MoneyText(f.paidVendors),
                          MoneyText(f.vendorBalance),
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
        if (receipts.isNotEmpty || stage != ProjectStage.estimate)
          section(
            'Money in from the client',
            empty: receipts.isEmpty,
            add: 'Receipt',
            onAdd: () => showReceiptEditor(context, s, projectId: project.id),
            BizTable(
              columns: const [
                'Date',
                'What',
                'Into',
                'Received',
                'Expected',
                'Difference',
              ],
              numeric: const {3, 4, 5},
              onTap: (i) => showReceiptEditor(context, s, receipt: receipts[i]),
              rows: [
                for (final r in receipts)
                  [
                    Text(fullDate(r.date)),
                    Text(
                      [r.description, ?r.invoiceNo].join(' · '),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(acc(r.accountId), overflow: TextOverflow.ellipsis),
                    MoneyText(r.amount, exact: true),
                    MoneyText(r.netExpected, exact: true),
                    MoneyText(r.variance, exact: true),
                  ],
              ],
            ),
          ),
        if (pays.isNotEmpty || stage != ProjectStage.estimate)
          section(
            'Payments to vendors',
            empty: pays.isEmpty,
            add: 'Payment',
            onAdd: () => showPaymentEditor(context, s, projectId: project.id),
            BizTable(
              columns: const [
                'Date',
                'Vendor',
                'For',
                'Base',
                'GST',
                'TDS held',
                'Paid (bank)',
                'From',
              ],
              numeric: const {3, 4, 5, 6},
              onTap: (i) => showPaymentEditor(context, s, payment: pays[i]),
              rows: [
                for (final p in pays)
                  [
                    Text(fullDate(p.date)),
                    Text(ven(p.vendorId), overflow: TextOverflow.ellipsis),
                    Text(
                      b.line(p.lineId)?.item ?? p.milestone ?? '-',
                      overflow: TextOverflow.ellipsis,
                    ),
                    MoneyText(p.base, exact: true),
                    MoneyText(p.gst, exact: true),
                    MoneyText(p.tds, exact: true),
                    MoneyText(p.net, exact: true),
                    Text(acc(p.accountId), overflow: TextOverflow.ellipsis),
                  ],
              ],
            ),
          ),
        if (expenses.isNotEmpty || stage != ProjectStage.estimate)
          section(
            'Project expenses',
            empty: expenses.isEmpty,
            add: 'Expense',
            onAdd: () => showExpenseEditor(context, s, projectId: project.id),
            BizTable(
              columns: const [
                'Date',
                'What',
                'Category',
                'Billed on',
                'Amount',
                'From',
              ],
              numeric: const {4},
              onTap: (i) => showExpenseEditor(context, s, expense: expenses[i]),
              rows: [
                for (final e in expenses)
                  [
                    Text(fullDate(e.date)),
                    Text(e.item, overflow: TextOverflow.ellipsis),
                    Text(e.category ?? '-'),
                    Text(e.billable ? 'Yes' : 'No'),
                    MoneyText(e.amount, exact: true),
                    Text(acc(e.accountId), overflow: TextOverflow.ellipsis),
                  ],
              ],
            ),
          ),
        section(
          'Documents',
          empty: docs.isEmpty,
          add: 'Document',
          onAdd: () => showDocEditor(context, s, projectId: project.id),
          BizTable(
            columns: const ['Type', 'Number', 'Date', 'Amount', 'Vendor'],
            numeric: const {3},
            onTap: (i) =>
                showDocEditor(context, s, doc: docs[i], projectId: project.id),
            rows: [
              for (final d in docs)
                [
                  Text(d.type.label),
                  Text(d.number),
                  Text(d.date == null ? '-' : fullDate(d.date!)),
                  Text(d.amount == null ? '-' : moneyExact(d.amount!)),
                  Text(d.vendorId == null ? '-' : ven(d.vendorId!)),
                ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (receipts.isEmpty && project.clientGstPct > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Expected from the client = (selling + billable expenses) + '
              '${pct(project.clientGstPct)} GST - ${pct(project.tdsPct)} TDS.',
              style: const TextStyle(fontSize: 12, color: NColors.muted),
            ),
          ),
      ],
    );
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
    final hasLines = s.book!.business.lines.any((l) => l.projectId == id);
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
