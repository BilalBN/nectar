// Profit and loss: every project, what you've collected, what you keep
// once GST and TDS settle, and where each rupee of TDS sits.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import '../info.dart';
import 'common.dart';
import 'pages.dart';

enum PnlView {
  beforeTax('Before tax'),
  withGst('With GST'),
  cash('Cash to you');

  const PnlView(this.label);
  final String label;
}

/// Colours for the parts of the profit.
const _inHand = Color(0xFF2E8C74);
const _held = Color(0xFFD99A3B);
const _govt = Color(0xFF6F86C4);
const _fee = Color(0xFFB8C2D9);

/// Only approved work counts here: estimates are on the Pipeline page.
List<ProjectFigures> activeWork(BusinessFigures f) => [
  for (final p in f.projects.values)
    if (f.stageOf(p.project.id) case final st
        when st != ProjectStage.cancelled && st != ProjectStage.estimate)
      p,
];

class PnlPage extends StatefulWidget {
  const PnlPage({super.key, required this.state});
  final AppState state;
  @override
  State<PnlPage> createState() => _PnlPageState();
}

class _PnlPageState extends State<PnlPage> {
  /// Only projects done by this company (null: all).
  String? company;
  PnlView view = PnlView.beforeTax;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final f = s.biz;
    final b = s.bizBook;
    final narrow = isNarrow(context);
    final all = activeWork(f);
    final list = [
      for (final p in all)
        if (company == null ||
            normalizeName(p.project.company ?? '') == normalizeName(company!))
          p,
    ];
    final estimates = f.projects.values
        .where((p) => f.stageOf(p.project.id) == ProjectStage.estimate)
        .length;
    Paise sum(Paise Function(ProjectFigures) g) =>
        list.fold(0, (a, p) => a + g(p));
    final splits = {for (final p in list) p.project.id: cashSplit(b, p)};
    final gsts = {for (final p in list) p.project.id: gstSplit(p)};
    Paise sumCash(Paise Function(CashSplit) g) =>
        splits.values.fold(0, (a, x) => a + g(x));
    Paise sumGst(Paise Function(GstSplit) g) =>
        gsts.values.fold(0, (a, x) => a + g(x));
    final expected = sum((p) => p.expected);
    final received = sum((p) => p.received);
    final profit = sum((p) => p.netMargin);
    final companies = {
      for (final p in all)
        if (p.project.company != null) p.project.company!,
    }.toList();
    final partners = b.partners.values.map((t) => t.company).join(' / ');
    final heldBy = partners.isEmpty ? 'billing partner' : partners;

    final tiles = switch (view) {
      PnlView.beforeTax => [
        StatTile(
          key: const Key('pnlExpected'),
          label: 'Clients pay in total',
          value: money(expected),
          amount: expected,
          info: 'For approved work, after the TDS clients cut.',
        ),
        StatTile(
          key: const Key('pnlReceived'),
          label: 'Collected',
          value: money(received),
          amount: received,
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
          amount: expected - received,
          warn: expected - received > 100,
          footnote: Text(
            '${list.where((p) => p.clientBalance > 100).length} projects',
          ),
        ),
        StatTile(
          key: const Key('pnlProfit'),
          label: 'Profit when done',
          value: money(profit),
          amount: profit,
          info:
              'Price less vendor cost and your own expenses. GST and TDS '
              'pass through, so they aren\'t in it. Before income tax.',
        ),
      ],
      PnlView.withGst => [
        StatTile(
          key: const Key('gstCharged'),
          label: 'GST you charge',
          value: money(sumGst((g) => g.charged)),
          amount: sumGst((g) => g.charged),
          info: 'Added to the client\'s bills. It goes on to the government.',
        ),
        StatTile(
          key: const Key('gstCredit'),
          label: 'GST credit on vendor bills',
          value: money(sumGst((g) => g.credit)),
          amount: sumGst((g) => g.credit),
          info:
              'GST on vendor bills you can set off. For a company not '
              'registered for GST it\'s a cost instead.',
        ),
        StatTile(
          key: const Key('gstNet'),
          label: 'GST to pay',
          value: money(sumGst((g) => g.net)),
          amount: sumGst((g) => g.net),
        ),
        StatTile(
          key: const Key('clientTds'),
          label: 'TDS clients cut',
          value: money(sum((p) => p.clientTdsAtEnd)),
          amount: sum((p) => p.clientTdsAtEnd),
          info: 'With the government. Comes back when that PAN files.',
        ),
      ],
      PnlView.cash => [
        StatTile(
          key: const Key('cashInHand'),
          label: 'Reaches you',
          value: money(sumCash((c) => c.inHand)),
          amount: sumCash((c) => c.inHand),
          info: 'Profit less the fee, and less what comes back later.',
        ),
        StatTile(
          key: const Key('cashHeld'),
          label: 'Held by $heldBy',
          value: money(sumCash((c) => c.gstHeld)),
          amount: sumCash((c) => c.gstHeld),
          info: 'GST credit they keep until their GST return settles.',
        ),
        StatTile(
          key: const Key('cashGovt'),
          label: 'With the government',
          value: money(sumCash((c) => c.clientTds + c.payoutTds)),
          amount: sumCash((c) => c.clientTds + c.payoutTds),
          info:
              'TDS the clients cut, and the TDS the billing partner cuts '
              'paying you. Comes back when you file.',
        ),
        StatTile(
          key: const Key('cashFee'),
          label: 'Partner fee',
          value: money(sumCash((c) => c.fee)),
          amount: sumCash((c) => c.fee),
          info: 'Set on each project: none, a fixed amount, or a %.',
        ),
      ],
    };

    return ListView(
      padding: bizPad(context),
      children: [
        const PageHeader('Profit and loss'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<PnlView>(
              key: const Key('pnlView'),
              showSelectedIcon: false,
              segments: [
                for (final v in PnlView.values)
                  ButtonSegment(value: v, label: Text(v.label)),
              ],
              selected: {view},
              onSelectionChanged: (v) => setState(() => view = v.first),
            ),
            if (companies.length > 1)
              DropdownButton<String?>(
                key: const Key('pnlCompany'),
                value: company,
                underline: const SizedBox.shrink(),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All')),
                  for (final c in companies)
                    DropdownMenuItem(value: c, child: Text('Done by $c')),
                ],
                onChanged: (v) => setState(() => company = v),
              ),
            if (estimates > 0)
              ActionChip(
                key: const Key('toPipeline'),
                avatar: const Icon(Icons.hourglass_empty, size: 16),
                label: Text(
                  '$estimates ${estimates == 1 ? 'estimate' : 'estimates'} in Pipeline',
                ),
                onPressed: () => s.goBiz(BizSection.pipeline),
              ),
          ],
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: TileGrid(key: ValueKey(view), tiles: tiles),
        ),
        const SizedBox(height: 16),
        if (view == PnlView.cash) ...[
          Panel(
            key: const Key('cashSplitBar'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(
                  'Where the profit of ${money(profit)} goes',
                  info:
                      'When every approved project is done and paid both '
                      'ways.',
                ),
                SplitBar(
                  parts: [
                    (
                      label: 'Reaches you',
                      value: sumCash((c) => c.inHand),
                      color: _inHand,
                      info: null,
                    ),
                    (
                      label: 'Held by $heldBy',
                      value: sumCash((c) => c.gstHeld),
                      color: _held,
                      info: 'GST credit, released after their return.',
                    ),
                    (
                      label: 'TDS with government',
                      value: sumCash((c) => c.clientTds + c.payoutTds),
                      color: _govt,
                      info: 'Comes back when you file.',
                    ),
                    (
                      label: 'Fee',
                      value: sumCash((c) => c.fee),
                      color: _fee,
                      info: null,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ] else if (view == PnlView.beforeTax && company == null) ...[
          TwoUp(sameHeight: true, _Today(state: s), _AtEnd(state: s)),
          const SizedBox(height: 20),
        ],
        SectionTitle(
          'By project',
          info: switch (view) {
            PnlView.beforeTax =>
              'Profit when done = price less vendor cost and your own '
                  'expenses. Cash so far = money in less money out.',
            PnlView.withGst =>
              'GST to pay = GST on the client\'s bills less the credit on '
                  'vendor bills.',
            PnlView.cash =>
              'How each project\'s profit splits when it\'s done.',
          },
        ),
        if (narrow)
          for (final p in list)
            _ProjectCard(
              state: s,
              p: p,
              headline: switch (view) {
                PnlView.beforeTax => ('Profit when done', p.netMargin),
                PnlView.withGst => ('GST to pay', gsts[p.project.id]!.net),
                PnlView.cash => ('Reaches you', splits[p.project.id]!.inHand),
              },
              cells: switch (view) {
                PnlView.beforeTax => [
                  ('Price', p.selling),
                  ('Vendor cost', p.cost),
                  ('Own expenses', p.ownExpenses),
                  ('Collected', p.received),
                  ('To collect', p.clientBalance),
                  ('Cash so far', p.cashProfit),
                ],
                PnlView.withGst => [
                  ('Price', p.selling),
                  ('GST charged', gsts[p.project.id]!.charged),
                  ('Client pays', p.selling + gsts[p.project.id]!.charged),
                  ('Vendor GST credit', gsts[p.project.id]!.credit),
                  ('TDS clients cut', p.clientTdsAtEnd),
                  ('Profit', p.netMargin),
                ],
                PnlView.cash => [
                  ('Profit', p.netMargin),
                  ('Fee', splits[p.project.id]!.fee),
                  ('Client TDS', splits[p.project.id]!.clientTds),
                  ('GST held', splits[p.project.id]!.gstHeld),
                  ('TDS paying you', splits[p.project.id]!.payoutTds),
                ],
              },
            )
        else
          Panel(
            key: const Key('pnlTable'),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: switch (view) {
              PnlView.beforeTax => BizTable(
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
                      _name(p),
                      Chip2.entity(p.project.company ?? '-'),
                      MoneyText(p.selling),
                      MoneyText(p.cost),
                      MoneyText(p.ownExpenses),
                      _Profit(p.netMargin, p.netMarginPct),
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
              PnlView.withGst => BizTable(
                columns: const [
                  'Project',
                  'Done by',
                  'Price',
                  'GST charged',
                  'Client pays',
                  'Vendor GST credit',
                  'GST to pay',
                  'TDS clients cut',
                ],
                numeric: const {2, 3, 4, 5, 6, 7},
                flex: const [5, 2, 3, 3, 3, 3, 3, 3],
                onTap: (i) =>
                    s.goBiz(BizSection.projects, project: list[i].project.id),
                rows: [
                  for (final p in list)
                    [
                      _name(p),
                      Chip2.entity(p.project.company ?? '-'),
                      MoneyText(p.selling),
                      MoneyText(gsts[p.project.id]!.charged),
                      MoneyText(p.selling + gsts[p.project.id]!.charged),
                      MoneyText(gsts[p.project.id]!.credit),
                      MoneyText(gsts[p.project.id]!.net, bold: true),
                      MoneyText(p.clientTdsAtEnd),
                    ],
                ],
                total: [
                  const Text('Total'),
                  const SizedBox.shrink(),
                  MoneyText(sum((p) => p.selling), bold: true),
                  MoneyText(sumGst((g) => g.charged), bold: true),
                  MoneyText(
                    sum((p) => p.selling) + sumGst((g) => g.charged),
                    bold: true,
                  ),
                  MoneyText(sumGst((g) => g.credit), bold: true),
                  MoneyText(sumGst((g) => g.net), bold: true),
                  MoneyText(sum((p) => p.clientTdsAtEnd), bold: true),
                ],
              ),
              PnlView.cash => BizTable(
                columns: const [
                  'Project',
                  'Done by',
                  'Profit',
                  'Fee',
                  'Client TDS',
                  'GST held',
                  'TDS paying you',
                  'Reaches you',
                ],
                numeric: const {2, 3, 4, 5, 6, 7},
                flex: const [5, 2, 3, 3, 3, 3, 3, 3],
                onTap: (i) =>
                    s.goBiz(BizSection.projects, project: list[i].project.id),
                rows: [
                  for (final p in list)
                    [
                      _name(p),
                      Chip2.entity(p.project.company ?? '-'),
                      MoneyText(p.netMargin),
                      MoneyText(splits[p.project.id]!.fee),
                      MoneyText(splits[p.project.id]!.clientTds),
                      MoneyText(splits[p.project.id]!.gstHeld),
                      MoneyText(splits[p.project.id]!.payoutTds),
                      MoneyText(splits[p.project.id]!.inHand, bold: true),
                    ],
                ],
                total: [
                  const Text('Total'),
                  const SizedBox.shrink(),
                  MoneyText(profit, bold: true),
                  MoneyText(sumCash((c) => c.fee), bold: true),
                  MoneyText(sumCash((c) => c.clientTds), bold: true),
                  MoneyText(sumCash((c) => c.gstHeld), bold: true),
                  MoneyText(sumCash((c) => c.payoutTds), bold: true),
                  MoneyText(sumCash((c) => c.inHand), bold: true),
                ],
              ),
            },
          ),
        if (view == PnlView.beforeTax) ...[
          const SizedBox(height: 20),
          _TdsWhere(state: s),
        ],
      ],
    );
  }
}

Widget _name(ProjectFigures p) => Text(
  '${p.project.code} · ${p.project.name}',
  overflow: TextOverflow.ellipsis,
);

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
  const _ProjectCard({
    required this.state,
    required this.p,
    required this.headline,
    required this.cells,
  });
  final AppState state;
  final ProjectFigures p;
  final (String, Paise) headline;
  final List<(String, Paise)> cells;

  @override
  Widget build(BuildContext context) {
    Widget cell((String, Paise) c) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [muted(c.$1, size: 11), MoneyText(c.$2)],
      ),
    );
    final rows = <List<(String, Paise)>>[
      for (var i = 0; i < cells.length; i += 3)
        cells.sublist(i, (i + 3).clamp(0, cells.length)),
    ];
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
                muted(headline.$1, size: 11),
                CountUp(
                  headline.$2,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: headline.$2 < 0 ? NColors.danger : null,
                  ),
                ),
                for (final r in rows) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final c in r) cell(c),
                      for (var i = r.length; i < 3; i++) const Spacer(),
                    ],
                  ),
                ],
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
