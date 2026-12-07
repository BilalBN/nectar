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

/// Ledger-link suggestions that want a decision.
int openLinkCount(AppState s) =>
    suggestLinks(s.book!).where((x) => x.kind != LinkKind.linked).length;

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
    final b = s.book!.business;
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
    final links = openLinkCount(s);
    final keep = f.keepAfterTax(companies);
    final byStage = <ProjectStage, int>{
      for (final p in b.projects) f.stageOf(p.id): 0,
    };
    for (final p in b.projects) {
      final st = f.stageOf(p.id);
      byStage[st] = byStage[st]! + 1;
    }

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
        if (links > 0) ...[
          Panel(
            color: NColors.warnTint,
            borderColor: NColors.warnBorder,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.link, color: NColors.warn, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$links business ${links == 1 ? 'payment needs' : 'payments need'} '
                    'a look against your personal ledger.',
                    style: const TextStyle(color: NColors.warn),
                  ),
                ),
                TextButton(
                  onPressed: () => s.goBiz(BizSection.links),
                  child: const Text('Check'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        TileGrid(
          tiles: [
            StatTile(
              key: const Key('clientsOwe'),
              label: 'To collect from clients',
              value: money(f.clientsOwe),
              warn: f.clientsOwe > 0,
              footnote: Text('${owing.length} projects waiting'),
              onTap: () => s.goBiz(BizSection.projects),
            ),
            StatTile(
              label: 'To pay vendors',
              value: money(f.vendorsOwed),
              footnote: Text('Paid so far ${money(f.paidVendorsGross)}'),
              onTap: () => s.goBiz(BizSection.vendors),
            ),
            StatTile(
              label: 'Cash from projects',
              value: money(f.cashProfit),
              footnote: const Text('In from clients, less paid out'),
              onTap: () => s.goBiz(BizSection.money),
            ),
            StatTile(
              key: const Key('keepAfterTax'),
              label: 'What you\'ll keep after tax',
              value: money(keep),
              footnote: const Text('Once GST and TDS settle'),
              onTap: () => s.goBiz(BizSection.tax),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TaxSummary(state: s),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(
                'Projects',
                trailing: TextButton(
                  onPressed: () => s.goBiz(BizSection.projects),
                  child: const Text('All projects'),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final st in [
                    ...ProjectStage.flow,
                    ProjectStage.cancelled,
                  ])
                    if ((byStage[st] ?? 0) > 0)
                      Chip2.quiet('${st.label} ${byStage[st]}'),
                ],
              ),
              const SizedBox(height: 10),
              KeyValue(
                'Selling price, approved work',
                Text('${money(f.selling)} · margin ${pct(f.marginPct)}'),
              ),
              KeyValue('Estimates not yet approved', MoneyText(f.pendingScope)),
              KeyValue(
                'Money held by third parties',
                MoneyText(f.heldByThirdParties),
              ),
            ],
          ),
        ),
        if (owing.isNotEmpty) ...[
          const SizedBox(height: 16),
          Panel(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SectionTitle('Waiting on clients'),
                ),
                for (final p in owing)
                  InkWell(
                    onTap: () =>
                        s.goBiz(BizSection.projects, project: p.project.id),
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
                                  '${p.project.code} · ${p.project.name}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    Chip2.entity(p.project.company ?? '-'),
                                    payStatusChip(p.payStatus),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              MoneyText(p.clientBalance, bold: true),
                              Text(
                                'of ${money(p.expected)}',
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
            ),
          ),
        ],
        const SizedBox(height: 16),
        Panel(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: SectionTitle('By company'),
              ),
              BizTable(
                columns: const [
                  'Company',
                  'Projects',
                  'Selling',
                  'To collect',
                  'To pay vendors',
                  'Profit after expenses',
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
