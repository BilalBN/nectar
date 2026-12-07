import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'dashboard.dart';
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
              normalizeName(p.project.company ?? '') == normalizeName(company!));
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
                  onTap: () => s.goBiz(BizSection.projects, project: p.project.id),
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

class ProjectDetail extends StatelessWidget {
  const ProjectDetail({super.key, required this.state, required this.project});
  final AppState state;
  final Project project;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final b = s.book!.business;
    final f = s.biz.projects[project.id]!;
    final lines = b.lines.where((l) => l.projectId == project.id).toList();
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
            BizAddButton(state: s, projectId: project.id),
          ],
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Chip2.entity(project.company ?? 'No company'),
            projectStatusChip(project.status),
            payStatusChip(f.payStatus),
          ],
        ),
        if (project.paymentFlow != null) ...[
          const SizedBox(height: 8),
          muted('Money flow: ${project.paymentFlow}', size: 13),
        ],
        const SizedBox(height: 16),
        TileGrid(
          tiles: [
            StatTile(
              label: 'Selling price',
              value: money(f.selling),
              footnote: muted('Cost ${money(f.cost)}'),
            ),
            StatTile(
              label: 'Margin',
              value: money(f.margin),
              footnote: muted(
                '${pct(f.marginPct)} · net ${moneyExact(f.netMargin)}',
              ),
            ),
            StatTile(
              label: 'Client still owes',
              value: money(f.clientBalance),
              warn: f.clientBalance > 100,
              footnote: muted(
                'Expected ${money(f.expected)} · got ${money(f.received)}',
              ),
            ),
            StatTile(
              label: 'You still owe vendors',
              value: money(f.vendorBalance),
              footnote: muted(
                'Payable ${money(f.payable)} · paid ${money(f.paidVendors)}',
              ),
            ),
            StatTile(
              label: 'Expenses',
              value: moneyExact(f.expenses),
              footnote: muted('Billed on ${money(f.billableExpenses)}'),
            ),
            StatTile(
              label: 'Cash profit so far',
              value: moneyExact(f.cashProfit),
            ),
            StatTile(
              label: 'Pending scope',
              value: money(f.pendingScope),
              footnote: muted('Quoted or deferred lines'),
            ),
            StatTile(
              label: 'GST collected · TDS by client',
              value: money(f.gstCollected),
              footnote: muted('TDS ${money(f.tdsByClient)}'),
            ),
          ],
        ),
        section(
          'Cost lines',
          empty: lines.isEmpty,
          add: 'Line',
          onAdd: () => showLineEditor(context, s, projectId: project.id),
          BizTable(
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
            total: [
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
        section(
          'Project expenses',
          empty: expenses.isEmpty,
          add: 'Expense',
          onAdd: () => showExpenseEditor(context, s, projectId: project.id),
          BizTable(
            columns: const ['Date', 'What', 'Category', 'Billed on', 'Amount', 'From'],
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
