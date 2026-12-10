// Profit and loss: every project, what you've collected, what you keep
// once GST and TDS settle, and where each rupee of TDS sits.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'pages.dart';

class PnlPage extends StatefulWidget {
  const PnlPage({super.key, required this.state});
  final AppState state;
  @override
  State<PnlPage> createState() => _PnlPageState();
}

class _PnlPageState extends State<PnlPage> {
  /// Only projects done by this company (null: all).
  String? company;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final f = s.biz;
    final narrow = isNarrow(context);
    final all = f.projects.values
        .where((p) => f.stageOf(p.project.id) != ProjectStage.cancelled)
        .toList();
    final list = [
      for (final p in all)
        if (company == null ||
            normalizeName(p.project.company ?? '') == normalizeName(company!))
          p,
    ];
    Paise sum(Paise Function(ProjectFigures) g) =>
        list.fold(0, (a, p) => a + g(p));
    final expected = sum((p) => p.expected);
    final received = sum((p) => p.received);
    final profit = sum((p) => p.netMargin);
    final companies = {
      for (final p in all)
        if (p.project.company != null) p.project.company!,
    }.toList();

    return ListView(
      padding: bizPad(context),
      children: [
        const PageHeader(
          'Profit and loss',
          subtitle:
              'Every project, what you\'ve collected, and what you keep '
              'once GST and TDS settle.',
        ),
        if (companies.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: company == null,
                onSelected: (_) => setState(() => company = null),
              ),
              for (final c in companies)
                ChoiceChip(
                  label: Text('Done by $c'),
                  selected: company == c,
                  onSelected: (_) => setState(() => company = c),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        TileGrid(
          tiles: [
            StatTile(
              key: const Key('pnlExpected'),
              label: 'Clients pay in total',
              value: money(expected),
              footnote: const Text('After the TDS they cut'),
            ),
            StatTile(
              key: const Key('pnlReceived'),
              label: 'Collected',
              value: money(received),
              footnote: Text(
                expected == 0
                    ? 'Nothing billed yet'
                    : '${(received * 100 / expected).round()}% of it',
              ),
            ),
            StatTile(
              key: const Key('pnlToCollect'),
              label: 'Still to collect',
              value: money(expected - received),
              warn: expected - received > 100,
              footnote: Text(
                '${list.where((p) => p.clientBalance > 100).length} projects',
              ),
            ),
            StatTile(
              key: const Key('pnlProfit'),
              label: 'Profit when done',
              value: money(profit),
              footnote: const Text('Before income tax'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (company == null) ...[
          TwoUp(sameHeight: true, _Today(state: s), _AtEnd(state: s)),
          const SizedBox(height: 20),
        ],
        const SectionTitle('By project'),
        muted(
          'Profit when done = price less vendor cost and your own expenses. '
          'GST and TDS pass through, so they aren\'t in it. Cash so far = '
          'money in less money out.',
          size: 13,
        ),
        const SizedBox(height: 8),
        if (narrow)
          for (final p in list) _ProjectCard(state: s, p: p)
        else
          Panel(
            key: const Key('pnlTable'),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: BizTable(
              columns: const [
                'Project',
                'Done by',
                'Price',
                'Vendor cost',
                'Own expenses',
                'Profit when done',
                'Collected',
                'Still to collect',
                'Cash so far',
              ],
              numeric: const {2, 3, 4, 5, 6, 7, 8},
              flex: const [5, 2, 3, 3, 3, 3, 3, 3, 3],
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
                    p.selling == 0 && p.pendingScope > 0
                        ? Text(
                            '${money(p.pendingScope)} est.',
                            style: const TextStyle(color: NColors.muted),
                          )
                        : MoneyText(p.selling),
                    MoneyText(p.cost),
                    MoneyText(p.ownExpenses),
                    p.selling == 0 && p.netMargin == 0
                        ? const Text(
                            '-',
                            style: TextStyle(color: NColors.muted),
                          )
                        : _Profit(p.netMargin, p.netMarginPct),
                    MoneyText(p.received),
                    MoneyText(p.clientBalance),
                    MoneyText(p.cashProfit),
                  ],
              ],
              total: [
                const Text('Total'),
                const SizedBox.shrink(),
                MoneyText(sum((p) => p.selling), bold: true),
                MoneyText(sum((p) => p.cost), bold: true),
                MoneyText(sum((p) => p.ownExpenses), bold: true),
                MoneyText(profit, bold: true),
                MoneyText(received, bold: true),
                MoneyText(expected - received, bold: true),
                MoneyText(sum((p) => p.cashProfit), bold: true),
              ],
            ),
          ),
        const SizedBox(height: 20),
        _TdsWhere(state: s),
      ],
    );
  }
}

class _Profit extends StatelessWidget {
  const _Profit(this.value, this.pctOf);
  final Paise value;
  final double pctOf;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      MoneyText(value, bold: true),
      if (value != 0)
        Text(
          pct(pctOf),
          style: const TextStyle(fontSize: 11, color: NColors.muted),
        ),
    ],
  );
}

/// A line of a worked sum: "- Vendor TDS to deposit   17,060".
Widget _step(String label, Paise v, {String? note, bool total = false}) =>
    Padding(
      padding: EdgeInsets.only(top: total ? 8 : 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: total ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                if (note != null) muted(note, size: 12),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            money(v),
            style: TextStyle(
              fontWeight: total ? FontWeight.w700 : FontWeight.w500,
              fontSize: total ? 16 : 14,
              color: v < 0 ? NColors.danger : null,
            ),
          ),
        ],
      ),
    );

class _Today extends StatelessWidget {
  const _Today({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final f = state.biz;
    final companies = state.bizCompanies;
    return Panel(
      key: const Key('holdToday'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('What you hold today'),
          _step(
            'Cash from projects',
            f.cashProfit,
            note: 'Money in from clients, less vendors and expenses',
          ),
          _step(
            '- TDS you cut from vendors',
            -f.tdsHeld,
            note: 'The government\'s money, to deposit',
          ),
          _step(
            '- GST to pay',
            -f.netGst(companies),
            note: 'Collected, less GST on vendor bills',
          ),
          _step(
            '+ TDS your clients cut',
            f.tdsClaimable,
            note: 'Comes back when you file',
          ),
          const Divider(height: 20),
          _step('What you keep', f.keepAfterTax(companies), total: true),
        ],
      ),
    );
  }
}

class _AtEnd extends StatelessWidget {
  const _AtEnd({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final f = state.biz;
    return Panel(
      key: const Key('holdAtEnd'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('When every project is done'),
          _step(
            'Profit when done',
            f.netMargin,
            note: 'All approved work, fully paid both ways',
          ),
          _step(
            '- TDS your clients will have cut',
            -f.clientTdsAtEnd,
            note: 'Held by the government for you',
          ),
          const Divider(height: 20),
          _step('In your accounts', f.inBankAtEnd, total: true),
          _step(
            '+ TDS credit',
            f.clientTdsAtEnd,
            note: 'Comes back when you file',
          ),
          const SizedBox(height: 8),
          muted(
            'GST you charge clients goes on to the government, so it isn\'t '
            'in these figures. Income tax on the profit isn\'t either.',
            size: 12,
          ),
        ],
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({required this.state, required this.p});
  final AppState state;
  final ProjectFigures p;

  @override
  Widget build(BuildContext context) {
    final estimate = p.selling == 0 && p.pendingScope > 0;
    Widget cell(String label, Paise v) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [muted(label, size: 11), MoneyText(v)],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        key: Key('pnl-${p.project.id}'),
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: () => state.goBiz(BizSection.projects, project: p.project.id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${p.project.code} · ${p.project.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Chip2.entity(p.project.company ?? '-'),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          muted('Profit when done', size: 11),
                          Text(
                            estimate && p.netMargin == 0
                                ? '-'
                                : money(p.netMargin),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: p.netMargin < 0 ? NColors.danger : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (estimate)
                      muted('${money(p.pendingScope)} quoted, not approved')
                    else if (p.netMargin != 0)
                      muted('${pct(p.netMarginPct)} of price'),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    cell('Price', p.selling),
                    cell('Vendor cost', p.cost),
                    cell('Own expenses', p.ownExpenses),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    cell('Collected', p.received),
                    cell('To collect', p.clientBalance),
                    cell('Cash so far', p.cashProfit),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Where each rupee of TDS is: the clients' TDS under whose PAN, and the
/// vendors' TDS by month, with the account it's sitting in.
class _TdsWhere extends StatelessWidget {
  const _TdsWhere({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final f = s.biz;
    final b = s.bizBook;
    final today = s.today;
    final holders = [
      for (final h in f.clientTdsByHolder)
        if (h.tds != 0) h,
    ];
    final toCome = [
      for (final p in f.projects.values)
        if (p.clientTdsToCome > 0) p,
    ];
    String whose(BizAccount a) => switch (a.ownership) {
      Ownership.own => 'Under your PAN',
      Ownership.company => 'Under the company\'s PAN',
      Ownership.thirdParty =>
        'Under someone else\'s PAN: ask them to pass it on',
    };
    String acc(String id) => b.account(id)?.name ?? id;

    return Column(
      key: const Key('tdsWhere'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('TDS: how much, and where'),
        const SizedBox(height: 4),
        Text(
          'TDS your clients cut: ${moneyExact(f.tdsWithGovernment)}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        muted(
          'The government holds it for whoever received the money. It comes '
          'back when that PAN files its return (check Form 26AS).',
          size: 13,
        ),
        const SizedBox(height: 8),
        listPanel([
          for (final h in holders)
            _Expand(
              key: Key('holder-${h.account.id}'),
              title: h.account.name,
              detail: whose(h.account),
              warn: h.account.isThirdParty,
              amount: h.tds,
              children: [
                for (final r in b.receipts.where(
                  (r) => r.accountId == h.account.id && r.tds != 0,
                ))
                  _subRow(
                    shortDate(r.date),
                    '${b.project(r.projectId)?.code ?? ''} · client paid '
                    '${moneyExact(r.amount)}',
                    r.tds,
                  ),
              ],
            ),
        ], empty: 'No client has cut TDS yet.'),
        if (toCome.isNotEmpty) ...[
          const SizedBox(height: 8),
          listPanel([
            _Expand(
              key: const Key('tdsToCome'),
              title: 'Still to be cut as clients pay',
              detail: 'Lands under the PAN of the account they pay into',
              amount: f.clientTdsToCome,
              children: [
                for (final p in toCome)
                  _subRow(
                    '',
                    '${p.project.code} · ${pct(p.project.tdsPct)} of what '
                        'is left',
                    p.clientTdsToCome,
                  ),
              ],
            ),
          ]),
        ],
        const SizedBox(height: 18),
        Text(
          'TDS you cut from vendors: ${moneyExact(f.tdsHeld)}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        muted(
          'This is the government\'s money, sitting in the account you paid '
          'from. Deposit each month\'s by the 7th of the next month (March: '
          'by 30 April), under each vendor\'s PAN.',
          size: 13,
        ),
        const SizedBox(height: 8),
        listPanel([
          for (final d in f.vendorTdsDue.reversed)
            _VendorMonth(state: s, due: d, today: today, acc: acc),
        ], empty: 'You haven\'t cut TDS from any vendor.'),
      ],
    );
  }
}

Widget _subRow(String date, String what, Paise v) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
  child: Row(
    children: [
      SizedBox(
        width: 52,
        child: Text(
          date,
          style: const TextStyle(fontSize: 12, color: NColors.muted),
        ),
      ),
      Expanded(
        child: Text(
          what,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13),
        ),
      ),
      const SizedBox(width: 8),
      Text(moneyExact(v), style: const TextStyle(fontSize: 13)),
    ],
  ),
);

/// A row that opens to show what it's made of.
class _Expand extends StatefulWidget {
  const _Expand({
    super.key,
    required this.title,
    required this.amount,
    required this.children,
    this.detail,
    this.warn = false,
    this.tags = const [],
    this.action,
  });
  final String title;
  final String? detail;
  final Paise amount;
  final List<Widget> children;
  final bool warn;
  final List<Widget> tags;
  final Widget? action;

  @override
  State<_Expand> createState() => _ExpandState();
}

class _ExpandState extends State<_Expand> {
  bool open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InkWell(
        onTap: () => setState(() => open = !open),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
          child: Row(
            children: [
              Icon(
                open ? Icons.expand_less : Icons.expand_more,
                size: 18,
                color: NColors.muted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    if (widget.detail != null || widget.tags.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ...widget.tags,
                            if (widget.detail != null)
                              Text(
                                widget.detail!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: widget.warn
                                      ? NColors.warn
                                      : NColors.muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                moneyExact(widget.amount),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
      if (open) ...[
        ...widget.children,
        if (widget.action != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: widget.action,
            ),
          )
        else
          const SizedBox(height: 8),
      ],
    ],
  );
}

class _VendorMonth extends StatelessWidget {
  const _VendorMonth({
    required this.state,
    required this.due,
    required this.today,
    required this.acc,
  });
  final AppState state;
  final TdsDue due;
  final DateTime today;
  final String Function(String) acc;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final b = s.bizBook;
    final done = b.tdsDeposited.contains(due.key);
    final late = !done && due.isOverdue(today);
    final where = {for (final p in due.payments) acc(p.accountId)}.join(', ');
    return _Expand(
      key: Key('tdsMonth-${due.key}'),
      title: monthTitle(due.month.year, due.month.month),
      detail: done
          ? 'Deposited'
          : '${late ? 'Was due' : 'Deposit'} by ${fullDate(due.dueBy)} · '
                'in $where',
      warn: late,
      tags: [
        if (done)
          const Chip2.good('Deposited')
        else if (late)
          const Chip2('Overdue', fg: NColors.danger, bg: Color(0xFFFDECEA)),
      ],
      amount: due.amount,
      action: TextButton(
        key: Key('tdsDeposit-${due.key}'),
        onPressed: () => s.setTdsDeposited(due.key, !done),
        child: Text(done ? 'Not deposited yet' : 'Mark as deposited'),
      ),
      children: [
        for (final p in due.payments)
          _subRow(
            shortDate(p.date),
            '${b.vendor(p.vendorId)?.name ?? '?'} · '
            '${b.project(p.projectId)?.code ?? 'advance'} · '
            '${pct(p.tdsPct)} of '
            '${money(p.base)} · from ${acc(p.accountId)}',
            p.tds,
          ),
      ],
    );
  }
}
