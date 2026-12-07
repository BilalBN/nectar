// Vendors, Money in and out, Tax, Accounts and Ledger links.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'forms.dart';

EdgeInsets _pad(BuildContext c) => EdgeInsets.all(isNarrow(c) ? 16 : 24);

Widget _listPanel(List<Widget> rows, {String? empty}) => Panel(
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
        if (i > 0) const Divider(height: 1, color: NColors.rule),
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
              style: const TextStyle(fontSize: 12, color: NColors.muted),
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
                        style: const TextStyle(
                          fontSize: 12,
                          color: NColors.muted,
                        ),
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
                style: const TextStyle(fontSize: 11, color: NColors.muted),
              ),
          ],
        ),
        if (onTap != null)
          const Padding(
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
    final open = s.book!.business.vendor(s.openVendorId);
    if (open != null) return _VendorDetail(state: s, vendor: open);
    final f = s.biz;
    final list = f.vendors.values.toList()
      ..sort((a, b) => b.balance.compareTo(a.balance));
    final owed = list.fold<Paise>(0, (a, v) => a + v.balance);
    return ListView(
      padding: _pad(context),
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
        _listPanel([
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
              trailingNote: 'paid ${money(v.paid)} of ${money(v.payable)}',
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
    final b = s.book!.business;
    final f = s.biz.vendors[vendor.id]!;
    final lines = b.lines.where((l) => l.vendorId == vendor.id).toList();
    final pays = b.payments.where((p) => p.vendorId == vendor.id).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return ListView(
      padding: _pad(context),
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
            StatTile(label: 'Paid', value: money(f.paid)),
            StatTile(
              label: 'Still to pay',
              value: money(f.balance),
              warn: f.balance > 0,
            ),
            StatTile(
              label: 'TDS you cut',
              value: money(pays.fold(0, (a, p) => a + p.tds)),
              footnote: Text(vendor.tdsSection ?? 'No TDS section set'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const SectionTitle('Work'),
        _listPanel([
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
        _listPanel([
          for (final p in pays)
            bizRow(
              date: shortDate(p.date),
              title:
                  '${b.project(p.projectId)?.code ?? ''} '
                  '${b.line(p.lineId)?.item ?? p.milestone ?? ''}',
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
    final b = s.book!.business;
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
                style: const TextStyle(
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
      padding: _pad(context),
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
        _listPanel([for (final r in rows) r.$2]),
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
    final b = s.book!.business;
    final companies = s.bizCompanies;
    final byCo = f.byCompany(companies).where((c) => c.count > 0).toList();
    final net = f.netGst(companies);
    return ListView(
      padding: _pad(context),
      children: [
        const PageHeader(
          'GST and TDS',
          subtitle: 'What the government owes you, and what you owe it',
        ),
        TaxSummary(state: s),
        const SizedBox(height: 16),
        const SectionTitle('TDS you cut from vendors, by month'),
        _listPanel([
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
                        style: const TextStyle(
                          fontSize: 11,
                          color: NColors.muted,
                        ),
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
        const SectionTitle('Registered for GST'),
        muted(
          'For these, GST on vendor bills comes back as input credit. For the '
          'others it\'s a cost of the project.',
          size: 13,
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
                        style: const TextStyle(
                          fontSize: 12,
                          color: NColors.muted,
                        ),
                      ),
                  ],
                ),
              ),
              MoneyText(v, exact: true, bold: strong),
            ],
          ),
        );
    return TwoUp(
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
    return ListView(
      padding: _pad(context),
      children: [
        PageHeader(
          'Business accounts',
          subtitle:
              'Where project money sits. Third-party accounts are '
              'friends\' or family\'s that clients paid into.',
          actions: [
            FilledButton.icon(
              onPressed: () => showBizAccountEditor(context, s),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New account'),
            ),
          ],
        ),
        _listPanel([
          for (final a in f.accounts.values)
            bizRow(
              title: a.account.name,
              detail: [
                switch (a.account.ownership) {
                  Ownership.own => 'Yours',
                  Ownership.company => 'Company',
                  Ownership.thirdParty => 'Third party',
                },
                if (a.account.ledgerAccountId != null)
                  'in your ledger as '
                      '${s.book!.account(a.account.ledgerAccountId)?.name ?? '?'}',
              ].join(' · '),
              tags: [
                if (a.account.isThirdParty) const Chip2.warn('Held for you'),
              ],
              trailing: Text(
                moneyExact(a.tracked),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: balanceColor(a.tracked),
                ),
              ),
              trailingNote: 'from projects',
              onTap: () => showBizAccountEditor(context, s, account: a.account),
            ),
        ]),
      ],
    );
  }
}

// ------------------------------------------------------------ ledger links

class LinksPage extends StatelessWidget {
  const LinksPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final all = suggestLinks(s.book!);
    List<LinkSuggestion> of(LinkKind k) =>
        all.where((x) => x.kind == k).toList();
    final ledgerName = {for (final a in s.book!.accounts) a.id: a.name};

    Widget moveRow(LinkSuggestion x, {required List<Widget> actions}) {
      final m = x.movement;
      final t = x.txn ?? x.proposed;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (m != null)
              Row(
                children: [
                  const Chip2.info('Business'),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${shortDate(m.date)} · ${m.label}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    moneyExact(m.amount),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            if (t != null && x.kind != LinkKind.missing) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Chip2.quiet('Ledger'),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${shortDate(t.date)} · ${t.description} · '
                      '${ledgerName[t.accountId] ?? ''}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    moneyExact(t.amount),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: x.difference != 0 ? NColors.warn : null,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: () => s.ignoreLink(x),
                  child: const Text('Not related'),
                ),
                ...actions,
              ],
            ),
          ],
        ),
      );
    }

    Widget section(String title, String sub, List<Widget> rows) => rows.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(title),
                muted(sub, size: 13),
                const SizedBox(height: 8),
                _listPanel(rows),
              ],
            ),
          );

    final linked = of(LinkKind.linked).length;
    final noLinks = !s.book!.business.accounts.any(
      (a) => a.ledgerAccountId != null,
    );
    return ListView(
      padding: _pad(context),
      children: [
        PageHeader(
          'Ledger links',
          subtitle: '$linked business payments match your personal ledger',
        ),
        if (noLinks)
          Panel(
            child: Text(
              'None of the business accounts is linked to your ledger yet. '
              'Open Accounts and set "Same account in my ledger" on yours '
              '(e.g. Bilal - HDFC is your HDFC Bank).',
            ),
          ),
        section(
          'Same payment, different amounts',
          'Probably one side was typed differently. Pick which is right.',
          [
            for (final x in [
              ...of(LinkKind.amountDiffers),
              ...of(LinkKind.drifted),
            ])
              moveRow(
                x,
                actions: [
                  OutlinedButton(
                    onPressed: () => s.approveLink(x),
                    child: const Text('Link as is'),
                  ),
                  FilledButton.tonal(
                    onPressed: () =>
                        s.approveLink(x, fix: LinkFix.ledgerFollows),
                    child: const Text('Ledger takes business amount'),
                  ),
                ],
              ),
          ],
        ),
        section(
          'Matches',
          'Same amount, same few days. Link them so they stay together.',
          [
            for (final x in of(LinkKind.match))
              moveRow(
                x,
                actions: [
                  FilledButton.tonal(
                    onPressed: () => s.approveLink(x),
                    child: const Text('Link'),
                  ),
                ],
              ),
          ],
        ),
        section(
          'Not in your ledger',
          'Business money through your own accounts that your personal '
              'ledger doesn\'t have.',
          [
            for (final x in of(LinkKind.missing))
              moveRow(
                x,
                actions: [
                  FilledButton.tonal(
                    onPressed: () => s.approveLink(x),
                    child: const Text('Add to ledger'),
                  ),
                ],
              ),
          ],
        ),
        section(
          'Only in your ledger',
          'Look like business payments, but nothing on the business side '
              'explains them.',
          [
            for (final x in of(LinkKind.onlyInLedger))
              moveRow(x, actions: const []),
          ],
        ),
        if (all.every((x) => x.kind == LinkKind.linked) && !noLinks)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: EmptyNote('Everything agrees.'),
          ),
      ],
    );
  }
}
