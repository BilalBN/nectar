import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'forms.dart';
import 'import_sheet.dart';

/// Ledger-link suggestions that want a decision.
int openLinkCount(AppState s) => suggestLinks(s.book!).where(
  (x) => x.kind != LinkKind.linked,
).length;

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
    final companies = f.byCompany(s.bizCompanies).where((c) => c.count > 0);
    final owing =
        f.projects.values.where((p) => p.clientBalance > 100).toList()
          ..sort((a, b) => b.clientBalance.compareTo(a.clientBalance));
    final links = openLinkCount(s);
    final net = f.netGst(s.bizCompanies);

    return ListView(
      padding: pad,
      children: [
        PageHeader(
          'Business',
          subtitle: 'All companies · ${b.projects.length} projects',
          actions: [BizAddButton(state: s)],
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
              label: 'Active projects',
              value: '${f.activeProjects}',
              footnote: muted('${f.completedProjects} completed'),
              onTap: () => s.goBiz(BizSection.projects),
            ),
            StatTile(
              label: 'Total selling price',
              value: money(f.selling),
              footnote: muted('Vendor cost ${money(f.cost)}'),
            ),
            StatTile(
              label: 'Margin',
              value: money(f.margin),
              footnote: muted(
                '${pct(f.marginPct)} · after expenses ${money(f.netMargin)}',
              ),
            ),
            StatTile(
              label: 'Pending scope (quoted, deferred)',
              value: money(f.pendingScope),
            ),
            StatTile(
              key: const Key('clientsOwe'),
              label: 'Clients still owe you',
              value: money(f.clientsOwe),
              warn: f.clientsOwe > 0,
            ),
            StatTile(
              label: 'You still owe vendors',
              value: money(f.vendorsOwed),
              onTap: () => s.goBiz(BizSection.vendors),
            ),
            StatTile(
              label: 'Held by third parties',
              value: money(f.heldByThirdParties),
              onTap: () => s.goBiz(BizSection.accounts),
            ),
            StatTile(
              label: 'Cash profit so far',
              value: moneyExact(f.cashProfit),
              footnote: muted('Received less vendors and expenses'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TwoUp(
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Cash vs paper'),
                KeyValue('Profit on paper (margin)', MoneyText(f.margin)),
                KeyValue('Cash received from clients', MoneyText(f.received)),
                KeyValue(
                  'Cash paid to vendors (net of TDS)',
                  MoneyText(f.paidVendorsNet),
                ),
                KeyValue('Expenses paid', MoneyText(f.expenses, exact: true)),
                KeyValue(
                  'Cash profit so far',
                  MoneyText(f.cashProfit, exact: true),
                  strong: true,
                ),
              ],
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(
                  'GST and TDS',
                  trailing: TextButton(
                    onPressed: () => s.goBiz(BizSection.tax),
                    child: const Text('Details'),
                  ),
                ),
                KeyValue('Net GST position', MoneyText(net)),
                KeyValue(
                  'Unrecoverable GST (a cost)',
                  MoneyText(f.unrecoverableGst(s.bizCompanies)),
                ),
                KeyValue('TDS held from vendors', MoneyText(f.tdsHeld)),
                KeyValue(
                  'TDS clients deducted (yours)',
                  MoneyText(f.tdsClaimable),
                ),
                KeyValue(
                  'TDS credited to third parties',
                  MoneyText(f.tdsCreditedToOthers),
                ),
              ],
            ),
          ),
        ),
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
                  'Margin',
                  'Received',
                  'Client owes',
                  'Vendors owed',
                  'Net margin',
                ],
                numeric: const {1, 2, 3, 4, 5, 6, 7},
                flex: const [3, 2, 3, 3, 3, 3, 3, 3],
                rows: [
                  for (final c in companies)
                    [
                      Chip2.entity(c.company),
                      Text('${c.count}'),
                      MoneyText(c.selling),
                      Text('${money(c.margin)} · ${pct(c.marginPct)}'),
                      MoneyText(c.received),
                      MoneyText(c.clientBalance),
                      MoneyText(c.vendorBalance),
                      MoneyText(c.netMargin),
                    ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (owing.isNotEmpty)
          Panel(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SectionTitle('Waiting on clients'),
                ),
                BizTable(
                  columns: const ['Project', 'Expected', 'Received', 'Still to come', 'Status'],
                  numeric: const {1, 2, 3},
                  onTap: (i) => s.goBiz(
                    BizSection.projects,
                    project: owing[i].project.id,
                  ),
                  rows: [
                    for (final p in owing)
                      [
                        Text(
                          '${p.project.code} · ${p.project.name}',
                          overflow: TextOverflow.ellipsis,
                        ),
                        MoneyText(p.expected),
                        MoneyText(p.received),
                        MoneyText(p.clientBalance, bold: true),
                        payStatusChip(p.payStatus),
                      ],
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        TwoUp(
          Panel(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SectionTitle('Money by account'),
                ),
                BizTable(
                  columns: const ['Account', 'Tracked'],
                  numeric: const {1},
                  onTap: (_) => s.goBiz(BizSection.accounts),
                  rows: [
                    for (final a in f.accounts.values)
                      [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                a.account.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (a.account.isThirdParty) ...[
                              const SizedBox(width: 6),
                              const Chip2.warn('Third party'),
                            ],
                          ],
                        ),
                        MoneyText(a.tracked, exact: true),
                      ],
                  ],
                ),
              ],
            ),
          ),
          Panel(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SectionTitle('Expenses by category'),
                ),
                BizTable(
                  columns: const ['Category', 'Total', 'Billed on', 'Your cost'],
                  numeric: const {1, 2, 3},
                  rows: [
                    for (final c in f.expensesByCategory.where(
                      (c) => c.total != 0,
                    ))
                      [
                        Text(c.category),
                        MoneyText(c.total, exact: true),
                        MoneyText(c.billable, exact: true),
                        MoneyText(c.ownCost, exact: true),
                      ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
