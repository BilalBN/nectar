import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'forms.dart';
import 'area.dart';
import 'import_sheet.dart';
import 'pages.dart';

/// "Add" menu used on several business pages.
class BizAddButton extends StatelessWidget {
  const BizAddButton({super.key, required this.state, this.projectId});
  final AppState state;
  final String? projectId;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      if (projectId == null)
        MenuItemButton(
          leadingIcon: const Icon(Icons.work_outline),
          onPressed: () => showProjectEditor(context, state),
          child: const Text('Project'),
        ),
      MenuItemButton(
        leadingIcon: const Icon(Icons.call_received),
        onPressed: () =>
            showReceiptEditor(context, state, projectId: projectId),
        child: const Text('Money in from a client'),
      ),
      MenuItemButton(
        leadingIcon: const Icon(Icons.call_made),
        onPressed: () =>
            showPaymentEditor(context, state, projectId: projectId),
        child: const Text('Payment to a vendor'),
      ),
      MenuItemButton(
        leadingIcon: const Icon(Icons.receipt_outlined),
        onPressed: () =>
            showExpenseEditor(context, state, projectId: projectId),
        child: const Text('Project expense'),
      ),
      MenuItemButton(
        leadingIcon: const Icon(Icons.swap_horiz),
        onPressed: () => showTransferEditor(context, state),
        child: const Text('Transfer between accounts'),
      ),
    ],
    builder: (context, c, _) => FilledButton.icon(
      key: const Key('bizAdd'),
      onPressed: () => c.isOpen ? c.close() : c.open(),
      icon: const Icon(Icons.add, size: 18),
      label: const Text('Add'),
    ),
  );
}

class BizDashboard extends StatelessWidget {
  const BizDashboard({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final b = s.bizBook;
    final pad = EdgeInsets.all(isNarrow(context) ? 16 : 24);
    if (b.isEmpty) {
      return ListView(
        padding: pad,
        children: [
          if (isNarrow(context)) ...[
            ModeSwitch(state: s),
            const SizedBox(height: 14),
          ],
          const PageHeader(
            'Business',
            subtitle: 'Projects, vendors, clients and the money between them',
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Bring in your Business Project Tracker',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                muted(
                  'Nectar reads Projects, Costs, Receipts, Vendor Payments, '
                  'Transfers, Expenses, Vendors and Accounts, works out every '
                  'figure the sheet does, and shows you that each one matches '
                  'before anything is saved.',
                  size: 13,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const Key('bizImport'),
                      onPressed: () => importBusinessSheet(context, s),
                      icon: const Icon(Icons.upload_file, size: 18),
                      label: const Text('Import the tracker (.xlsx)'),
                    ),
                    OutlinedButton(
                      onPressed: () => showProjectEditor(context, s),
                      child: const Text('Start with a project'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }

    final f = s.biz;
    final companies = s.bizCompanies;
    final narrow = isNarrow(context);
    final owing = f.projects.values.where((p) => p.clientBalance > 100).toList()
      ..sort((a, b) => b.clientBalance.compareTo(a.clientBalance));
    final keep = f.keepAfterTax(companies);

    return ListView(
      padding: pad,
      children: [
        if (narrow) ...[ModeSwitch(state: s), const SizedBox(height: 14)],
        PageHeader(
          'Business',
          subtitle:
              '${b.projects.length} projects · '
              '${f.activeProjects} active',
        ),
        TileGrid(
          tiles: [
            StatTile(
              key: const Key('clientsOwe'),
              label: 'To collect from clients',
              value: money(f.clientsOwe),
              amount: f.clientsOwe,
              warn: f.clientsOwe > 0,
              footnote: Text(
                '${owing.length} ${owing.length == 1 ? 'project' : 'projects'} waiting',
              ),
              onTap: () =>
                  s.goBiz(BizSection.projects, stage: ProjectStage.invoiced),
            ),
            StatTile(
              key: const Key('vendorsOwed'),
              label: 'To pay vendors',
              value: money(f.vendorsOwed),
              amount: f.vendorsOwed,
              footnote: Text('Paid so far ${money(f.paidVendorsGross)}'),
              onTap: () => s.goBiz(BizSection.vendors),
            ),
            StatTile(
              key: const Key('cashProfit'),
              label: 'Cash from projects',
              value: money(f.cashProfit),
              amount: f.cashProfit,
              footnote: const Text('In from clients, less paid out'),
              onTap: () => s.goBiz(BizSection.pnl),
            ),
            StatTile(
              key: const Key('keepAfterTax'),
              label: "What you'll keep after tax",
              value: money(keep),
              amount: keep,
              footnote: const Text('Once GST and TDS settle'),
              onTap: () => s.goBiz(BizSection.pnl),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TwoUp(sameHeight: true, NeedsYou(state: s), Pipeline(state: s)),
        const SizedBox(height: 16),
        TaxSummary(state: s),
        const SizedBox(height: 16),
        Panel(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: SectionTitle('By who does the work'),
              ),
              BizTable(
                columns: const [
                  'Done by',
                  'Projects',
                  'Price',
                  'To collect',
                  'To pay vendors',
                  'Profit',
                ],
                numeric: const {1, 2, 3, 4, 5},
                flex: const [3, 2, 3, 3, 3, 3],
                rows: [
                  for (final c
                      in f.byCompany(companies).where((c) => c.count > 0))
                    [
                      Chip2.entity(c.company),
                      Text('${c.count}'),
                      MoneyText(c.selling),
                      MoneyText(c.clientBalance),
                      MoneyText(c.vendorBalance),
                      MoneyText(c.netMargin),
                    ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What needs you now, most urgent first. Each line opens where it's done.
class NeedsYou extends StatelessWidget {
  const NeedsYou({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final f = s.biz;
    final today = s.today;
    final items = <(IconData, Color, String, String?, VoidCallback)>[];

    for (final (d, p) in f.overdueInvoices(today)) {
      final days = today.difference(d.dueDate!).inDays;
      items.add((
        Icons.schedule,
        NColors.danger,
        'Invoice ${d.number} · ${p.project.code} is $days ${days == 1 ? 'day' : 'days'} overdue',
        '${money(p.clientBalance)} to collect',
        () => s.goBiz(BizSection.projects, project: p.project.id),
      ));
    }
    final todo = s.bizTodo;
    if (todo.count > 0) {
      final settle = todo.exact.length + todo.differing.length;
      items.add((
        Icons.sell_outlined,
        NColors.biz,
        [
          if (todo.inbox.isNotEmpty)
            '${todo.inbox.length} ${todo.inbox.length == 1 ? 'payment looks' : 'payments look'} like business',
          if (settle > 0)
            '$settle tracker ${settle == 1 ? 'record' : 'records'} to settle with the bank',
        ].join(', '),
        'Tag them so each payment is kept once',
        () => s.goBiz(BizSection.toTag),
      ));
    }
    // Vendor TDS not deposited yet: every overdue month, else the next.
    final open = f.vendorTdsOpen;
    final late = [
      for (final d in open)
        if (d.isOverdue(today)) d,
    ];
    if (late.isNotEmpty) {
      final amount = late.fold<Paise>(0, (a, d) => a + d.amount);
      items.insert(0, (
        Icons.account_balance_outlined,
        NColors.danger,
        'TDS ${moneyExact(amount)} was due by ${shortDate(late.last.dueBy)}',
        'Deposit it, then mark it in Profit and loss',
        () => s.goBiz(BizSection.pnl),
      ));
    } else if (open.isNotEmpty) {
      final d = open.first;
      final days = d.dueBy.difference(today).inDays;
      items.add((
        Icons.account_balance_outlined,
        days <= 3 ? NColors.danger : NColors.warn,
        'TDS ${moneyExact(d.amount)} to deposit by ${shortDate(d.dueBy)}',
        days == 0 ? 'Due today' : 'In $days ${days == 1 ? 'day' : 'days'}',
        () => s.goBiz(BizSection.pnl),
      ));
    }
    final waiting = f.projects.values
        .where((p) => f.stageOf(p.project.id) == ProjectStage.estimate)
        .toList();
    if (waiting.isNotEmpty) {
      final value = waiting.fold<Paise>(0, (a, p) => a + p.pendingScope);
      items.add((
        Icons.hourglass_empty,
        NColors.muted,
        '${waiting.length} ${waiting.length == 1 ? 'estimate' : 'estimates'} waiting for the client',
        '${money(value)} in all',
        () => s.goBiz(BizSection.projects, stage: ProjectStage.estimate),
      ));
    }

    return Panel(
      key: const Key('needsYou'),
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: SectionTitle('Needs you'),
          ),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: EmptyNote('Nothing right now.'),
            ),
          for (final (icon, color, title, sub, onTap) in items)
            InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 18, color: color),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                          if (sub != null) muted(sub),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: NColors.muted,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Projects by stage as one bar: how much is at each step, from estimate
/// to paid. Tap a stage to see its projects.
class Pipeline extends StatelessWidget {
  const Pipeline({super.key, required this.state});
  final AppState state;

  static const _colors = {
    ProjectStage.estimate: Color(0xFFB8C2D9),
    ProjectStage.approved: Color(0xFF6F86C4),
    ProjectStage.invoiced: Color(0xFFD99A3B),
    ProjectStage.paid: Color(0xFF2E8C74),
    ProjectStage.done: Color(0xFF8FBFAF),
  };

  @override
  Widget build(BuildContext context) {
    final s = state;
    final pipe = s.biz.pipeline;
    final stages = [
      for (final st in ProjectStage.flow)
        if ((pipe[st]?.$1 ?? 0) > 0) st,
    ];
    final total = stages.fold<Paise>(0, (a, st) => a + pipe[st]!.$2);
    String what(ProjectStage st) => switch (st) {
      ProjectStage.estimate => 'quoted, not approved',
      ProjectStage.approved => 'approved, not invoiced',
      ProjectStage.invoiced => 'still to collect',
      ProjectStage.paid => 'collected',
      ProjectStage.done => 'collected, closed',
      ProjectStage.cancelled => '',
    };
    return Panel(
      key: const Key('pipeline'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Pipeline',
            trailing: TextButton(
              key: const Key('openPipeline'),
              onPressed: () => s.goBiz(BizSection.pipeline),
              child: const Text('Estimates'),
            ),
          ),
          if (stages.isEmpty)
            const EmptyNote('No projects yet.')
          else ...[
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, t, child) => Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(widthFactor: t, child: child),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 14,
                  child: Row(
                    children: [
                      for (final st in stages)
                        Expanded(
                          // At least a sliver for a stage with projects.
                          flex: total == 0
                              ? 1
                              : (pipe[st]!.$2 * 1000 ~/ total).clamp(20, 1000),
                          child: InkWell(
                            onTap: () =>
                                s.goBiz(BizSection.projects, stage: st),
                            child: Container(color: _colors[st]),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            for (final st in stages)
              InkWell(
                key: Key('pipe-${st.name}'),
                onTap: () => s.goBiz(BizSection.projects, stage: st),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: _colors[st],
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${st.label} ${pipe[st]!.$1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              TextSpan(
                                text: '  ${what(st)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: NColors.muted,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        money(pipe[st]!.$2),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
