// Vendors, Money in and out, Tax and Accounts.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../editors.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'forms.dart';
import 'partner_ui.dart';

EdgeInsets bizPad(BuildContext c) => EdgeInsets.all(isNarrow(c) ? 16 : 24);

Widget listPanel(List<Widget> rows, {String? empty}) => Panel(
  padding: EdgeInsets.zero,
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (rows.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: EmptyNote(empty ?? 'Nothing yet.'),
        ),
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0) Divider(height: 1, color: NColors.rule),
        rows[i],
      ],
    ],
  ),
);

/// One line in a list: title and detail on the left, amount on the right.
Widget bizRow({
  Key? key,
  required String title,
  String? detail,
  List<Widget> tags = const [],
  Widget? trailing,
  String? trailingNote,
  VoidCallback? onTap,
  String? date,
}) => InkWell(
  key: key,
  onTap: onTap,
  child: Padding(
    padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
    child: Row(
      children: [
        if (date != null)
          SizedBox(
            width: 52,
            child: Text(
              date,
              style: TextStyle(fontSize: 12, color: NColors.muted),
            ),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              if (detail != null || tags.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ...tags,
                    if (detail != null)
                      Text(
                        detail,
                        style: TextStyle(fontSize: 12, color: NColors.muted),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ?trailing,
            if (trailingNote != null)
              Text(
                trailingNote,
                style: TextStyle(fontSize: 11, color: NColors.muted),
              ),
          ],
        ),
        if (onTap != null)
          Padding(
            padding: EdgeInsets.only(left: 4),
            child: Icon(Icons.chevron_right, size: 18, color: NColors.muted),
          ),
      ],
    ),
  ),
);

// ----------------------------------------------------------------- vendors

class VendorsPage extends StatelessWidget {
  const VendorsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final open = s.bizBook.vendor(s.openVendorId);
    if (open != null) return _VendorDetail(state: s, vendor: open);
    final f = s.biz;
    final list = f.vendors.values.toList()
      ..sort((a, b) => b.balance.compareTo(a.balance));
    final owed = list.fold<Paise>(0, (a, v) => a + v.balance);
    return ListView(
      padding: bizPad(context),
      children: [
        PageHeader(
          'Vendors',
          subtitle: '${list.length} vendors · you owe ${money(owed)}',
          actions: [
            FilledButton.icon(
              key: const Key('newVendor'),
              onPressed: () => showVendorEditor(context, s),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New vendor'),
            ),
          ],
        ),
        listPanel([
          for (final v in list)
            bizRow(
              title: v.vendor.name,
              detail: [
                ?v.vendor.type,
                '${v.approvedLines} approved ${v.approvedLines == 1 ? 'line' : 'lines'}',
              ].join(' · '),
              trailing: Text(
                v.balance > 0 ? money(v.balance) : 'Settled',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: v.balance > 0 ? NColors.warn : NColors.accent,
                ),
              ),
              trailingNote:
                  'paid ${money(v.paid)} of ${money(v.payable)}'
                  '${v.advances > 0 ? ' + advance ${money(v.advances)}' : ''}',
              onTap: () => s.goBiz(BizSection.vendors, vendor: v.vendor.id),
            ),
        ], empty: 'No vendors yet. They\'re added as you add estimate lines.'),
      ],
    );
  }
}

class _VendorDetail extends StatelessWidget {
  const _VendorDetail({required this.state, required this.vendor});
  final AppState state;
  final Vendor vendor;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final b = s.bizBook;
    final f = s.biz.vendors[vendor.id]!;
    final lines = b.lines.where((l) => l.vendorId == vendor.id).toList();
    final pays = b.payments.where((p) => p.vendorId == vendor.id).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return ListView(
      padding: bizPad(context),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => s.goBiz(BizSection.vendors),
            icon: const Icon(Icons.arrow_back, size: 16),
            label: const Text('Vendors'),
          ),
        ),
        PageHeader(
          vendor.name,
          subtitle: [
            ?vendor.type,
            ?vendor.services,
            ?vendor.contact,
          ].join(' · '),
          actions: [
            OutlinedButton(
              onPressed: () => showVendorEditor(context, s, vendor: vendor),
              child: const Text('Edit'),
            ),
            FilledButton.icon(
              onPressed: () => showPaymentEditor(
                context,
                s,
                draft: BizDraft(text: '', date: s.today)
                  ..vendorId = vendor.id
                  ..kind = MovementKind.vendorPayment,
              ),
              icon: const Icon(Icons.call_made, size: 18),
              label: const Text('Pay'),
            ),
          ],
        ),
        TileGrid(
          tiles: [
            StatTile(label: 'Their bills (with GST)', value: money(f.payable)),
            StatTile(
              label: 'Paid',
              value: money(f.paid + f.advances),
              amount: f.paid + f.advances,
              footnote: Text(
                f.advances > 0
                    ? 'Includes ${money(f.advances)} advance, not set up yet'
                    : 'Against their bills',
              ),
            ),
            StatTile(
              label: 'Still to pay',
              value: money(f.balance),
              amount: f.balance,
              warn: f.balance > 0,
            ),
            StatTile(
              label: 'TDS you cut',
              value: money(pays.fold(0, (a, p) => a + p.tds)),
              amount: pays.fold<Paise>(0, (a, p) => a + p.tds),
              footnote: Text(vendor.tdsSection ?? 'No TDS section set'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const SectionTitle('Work'),
        listPanel([
          for (final l in lines)
            bizRow(
              title: l.item,
              detail: b.project(l.projectId)?.code,
              tags: [lineStatusChip(l.status)],
              trailing: Text(money(l.payable)),
              trailingNote: 'paid ${money(s.biz.lines[l.id]!.paid)}',
              onTap: () =>
                  showLineEditor(context, s, projectId: l.projectId, line: l),
            ),
        ]),
        const SizedBox(height: 16),
        const SectionTitle('Payments'),
        listPanel([
          for (final p in pays)
            bizRow(
              date: shortDate(p.date),
              title: p.projectId == null
                  ? 'Advance${p.milestone == null ? '' : ' · ${p.milestone}'}'
                  : '${b.project(p.projectId)?.code ?? ''} '
                        '${b.line(p.lineId)?.item ?? p.milestone ?? ''}',
              tags: [if (p.projectId == null) const Chip2.warn('Advance')],
              detail: b.account(p.accountId)?.name,
              trailing: Text(
                moneyExact(p.net),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              trailingNote: p.tds == 0 ? null : 'TDS ${moneyExact(p.tds)}',
              onTap: () => showPaymentEditor(context, s, payment: p),
            ),
        ]),
      ],
    );
  }
}

// ------------------------------------------------------- money in and out

enum _MoneyKind { all, inn, out, expenses, transfers }

class MoneyPage extends StatefulWidget {
  const MoneyPage({super.key, required this.state});
  final AppState state;
  @override
  State<MoneyPage> createState() => _MoneyPageState();
}

class _MoneyPageState extends State<MoneyPage> {
  var kind = _MoneyKind.all;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final b = s.bizBook;
    String code(String? id) => b.project(id)?.code ?? '';
    String acc(String id) => b.account(id)?.name ?? '?';
    final rows = <(DateTime, Widget)>[
      if (kind == _MoneyKind.all || kind == _MoneyKind.inn)
        for (final r in b.receipts)
          (
            r.date,
            bizRow(
              date: shortDate(r.date),
              title:
                  'From ${b.project(r.projectId)?.client ?? 'client'} · '
                  '${code(r.projectId)}',
              detail: [
                if (r.description.isNotEmpty) r.description,
                'into ${acc(r.accountId)}',
              ].join(' · '),
              trailing: Text(
                '+${moneyExact(r.amount)}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: NColors.accent,
                ),
              ),
              onTap: () => showReceiptEditor(context, s, receipt: r),
            ),
          ),
      if (kind == _MoneyKind.all || kind == _MoneyKind.out)
        for (final p in b.payments)
          (
            p.date,
            bizRow(
              date: shortDate(p.date),
              title:
                  'To ${b.vendor(p.vendorId)?.name ?? 'vendor'} · '
                  '${code(p.projectId)}',
              detail: [
                ?b.line(p.lineId)?.item,
                'from ${acc(p.accountId)}',
              ].join(' · '),
              trailing: Text(
                '-${moneyExact(p.net)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => showPaymentEditor(context, s, payment: p),
            ),
          ),
      if (kind == _MoneyKind.all || kind == _MoneyKind.expenses)
        for (final e in b.expenses)
          (
            e.date,
            bizRow(
              date: shortDate(e.date),
              title: '${e.item} · ${code(e.projectId)}',
              detail: [?e.category, 'from ${acc(e.accountId)}'].join(' · '),
              tags: [if (e.billable) const Chip2.info('Billed on')],
              trailing: Text(
                '-${moneyExact(e.amount)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => showExpenseEditor(context, s, expense: e),
            ),
          ),
      if (kind == _MoneyKind.all || kind == _MoneyKind.transfers)
        for (final t in b.transfers)
          (
            t.date,
            bizRow(
              date: shortDate(t.date),
              title: '${acc(t.fromId)} → ${acc(t.toId)}',
              detail: t.notes,
              trailing: Text(
                moneyExact(t.amount),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => showTransferEditor(context, s, transfer: t),
            ),
          ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final f = s.biz;
    return ListView(
      padding: bizPad(context),
      children: [
        PageHeader(
          'Money in and out',
          subtitle:
              'In ${money(f.received)} · out to vendors '
              '${money(f.paidVendorsNet)} · expenses ${money(f.expenses)}',
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (k, l) in const [
              (_MoneyKind.all, 'All'),
              (_MoneyKind.inn, 'From clients'),
              (_MoneyKind.out, 'To vendors'),
              (_MoneyKind.expenses, 'Expenses'),
              (_MoneyKind.transfers, 'Transfers'),
            ])
              ChoiceChip(
                label: Text(l),
                selected: kind == k,
                onSelected: (_) => setState(() => kind = k),
              ),
          ],
        ),
        const SizedBox(height: 12),
        listPanel([for (final r in rows) r.$2]),
      ],
    );
  }
}

// --------------------------------------------------------------------- tax

class TaxPage extends StatelessWidget {
  const TaxPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final f = s.biz;
    final b = s.bizBook;
    final companies = s.bizCompanies;
    final byCo = f.byCompany(companies).where((c) => c.count > 0).toList();
    final net = f.netGst(companies);
    return ListView(
      padding: bizPad(context),
      children: [
        const PageHeader(
          'GST and TDS',
          subtitle: 'What the government owes you, and what you owe it',
        ),
        TaxSummary(state: s),
        const SizedBox(height: 16),
        const SectionTitle('TDS you cut from vendors, by month'),
        listPanel([
          for (final d in f.vendorTdsDue.reversed)
            bizRow(
              title: monthTitle(d.month.year, d.month.month),
              detail:
                  'Deposit by ${fullDate(d.dueBy)}, under each '
                  'vendor\'s PAN',
              trailing: Text(
                moneyExact(d.amount),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
        ], empty: 'You haven\'t cut TDS from any vendor.'),
        const SizedBox(height: 16),
        const SectionTitle('By company'),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: BizTable(
            columns: const [
              'Company',
              'GST collected',
              'GST on vendor bills',
              'GST to pay',
              'TDS clients cut',
              'TDS you cut',
            ],
            numeric: const {1, 2, 3, 4, 5},
            rows: [
              for (final c in byCo)
                [
                  Row(
                    children: [
                      Chip2.entity(c.company),
                      const SizedBox(width: 6),
                      Text(
                        b.isGstRegistered(c.company) ? 'GST' : 'No GST',
                        style: TextStyle(fontSize: 11, color: NColors.muted),
                      ),
                    ],
                  ),
                  MoneyText(c.gstCollected),
                  MoneyText(c.vendorGst),
                  MoneyText(
                    c.gstCollected -
                        (b.isGstRegistered(c.company) ? c.vendorGst : 0),
                  ),
                  MoneyText(c.tdsByClient),
                  MoneyText(c.vendorTds),
                ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        const SectionTitle(
          'Companies with a GST number',
          info:
              'Tick each of your companies that is registered for GST (has a '
              'GSTIN). For these, the GST you pay on vendor bills is taken off '
              'the GST you collect from clients, so you only pay the '
              'difference ("GST to pay" above). For a company without a GST '
              'number, the GST on its vendor bills is just part of what the '
              'project costs, and it collects no GST.',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in companies)
              FilterChip(
                label: Text(c),
                selected: b.isGstRegistered(c),
                onSelected: (v) => s.setGstRegistered(c, v),
              ),
          ],
        ),
        if (net < 0) ...[
          const SizedBox(height: 12),
          muted(
            'GST credit of ${moneyExact(-net)}: more GST paid on vendor bills '
            'than collected so far.',
          ),
        ],
        const SizedBox(height: 20),
        PartnerTermsPanel(state: s),
      ],
    );
  }
}

/// The plain-words tax panel, used on the dashboard and the Tax page.
class TaxSummary extends StatelessWidget {
  const TaxSummary({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final f = s.biz;
    final companies = s.bizCompanies;
    final net = f.netGst(companies);
    final due = f.vendorTdsDue;
    final nextDue = due.isEmpty ? null : due.last.dueBy;
    Widget line(String label, Paise v, {String? note, bool strong = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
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
                        fontSize: 13,
                        fontWeight: strong ? FontWeight.w600 : null,
                      ),
                    ),
                    if (note != null)
                      Text(
                        note,
                        style: TextStyle(fontSize: 12, color: NColors.muted),
                      ),
                  ],
                ),
              ),
              MoneyText(v, exact: true, bold: strong),
            ],
          ),
        );
    return TwoUp(
      sameHeight: true,
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionTitle('Government owes you'),
            line(
              'TDS clients cut from your payments',
              f.tdsClaimable,
              note: 'Comes back when you file your return',
            ),
            if (f.tdsCreditedToOthers != 0)
              line(
                'TDS credited to someone else\'s PAN',
                f.tdsCreditedToOthers,
                note: 'Paid into a third party\'s account; theirs to claim',
              ),
          ],
        ),
      ),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionTitle('You owe the government'),
            line(
              'TDS you cut from vendors',
              f.tdsHeld,
              note: nextDue == null
                  ? null
                  : 'Due by the 7th of the month after each payment',
            ),
            line(
              net >= 0 ? 'GST to pay' : 'GST credit',
              net,
              note: 'GST collected less GST on vendor bills',
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- accounts

class BizAccountsPage extends StatelessWidget {
  const BizAccountsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final f = s.biz;
    final all = f.accounts.values.toList();
    final mine = [
      for (final a in all)
        if (ledgerIdOf(a.account.id) != null &&
            (a.received != 0 ||
                a.paidOut != 0 ||
                a.transfersIn != 0 ||
                a.transfersOut != 0))
          a,
    ];
    final others = [
      for (final a in all)
        if (ledgerIdOf(a.account.id) == null) a,
    ];
    Widget amount(Paise v) => Text(
      moneyExact(v),
      style: TextStyle(fontWeight: FontWeight.w600, color: balanceColor(v)),
    );
    return ListView(
      padding: bizPad(context),
      children: [
        PageHeader(
          'Business accounts',
          info:
              'Company accounts, and friends\' or family\'s accounts that '
              'clients paid into. Your own accounts are the ones in your '
              'ledger.',
          actions: [
            FilledButton.icon(
              onPressed: () => showBizAccountEditor(context, s),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New account'),
            ),
          ],
        ),
        const SectionTitle('Company and third-party'),
        listPanel([
          for (final a in others)
            bizRow(
              title: a.account.name,
              detail: switch (a.account.ownership) {
                Ownership.own => 'Yours, kept here only',
                Ownership.company => 'Company',
                Ownership.thirdParty => 'Third party',
              },
              tags: [
                if (a.account.isThirdParty) const Chip2.warn('Held for you'),
              ],
              trailing: amount(a.tracked),
              trailingNote: 'from projects',
              onTap: () => showBizAccountEditor(context, s, account: a.account),
            ),
        ], empty: 'None yet.'),
        if (mine.isNotEmpty) ...[
          const SizedBox(height: 16),
          const SectionTitle(
            'In your personal ledger',
            info:
                'Accounts you also keep in Personal, yours or someone else\'s. '
                'Business money through these shows in your personal balance '
                'too, recorded once. The figure here is the business part '
                'only. Tap one to change or remove the link.',
          ),
          const SizedBox(height: 8),
          listPanel([
            for (final a in mine)
              bizRow(
                key: Key('bizacc-${a.account.id}'),
                title: a.account.name,
                tags: [
                  if (s.book!.account(ledgerIdOf(a.account.id))?.ownership ==
                      Ownership.thirdParty)
                    const Chip2.info('Someone else\'s'),
                ],
                detail:
                    'in ${money(a.received + a.transfersIn)} · out '
                    '${money(a.paidOut + a.transfersOut)}',
                trailing: amount(a.tracked),
                trailingNote: 'net from projects',
                onTap: () {
                  final lid = ledgerIdOf(a.account.id);
                  final tracker = s.book!.business.accounts
                      .where((x) => x.ledgerAccountId == lid)
                      .firstOrNull;
                  if (tracker != null) {
                    showBizAccountEditor(context, s, account: tracker);
                  } else if (s.book!.account(lid) case final acc?) {
                    showAccountEditor(context, s, account: acc);
                  }
                },
              ),
          ]),
        ],
      ],
    );
  }
}
