// "To tag": business money in your ledger that isn't tagged yet, and
// tracker records that are the same money as entries in your bank.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'forms.dart';
import 'partner_ui.dart';
import 'pages.dart';

Future<void> _openTag(
  BuildContext context,
  AppState s,
  Txn t, {
  BizTag? guess,
  String? newVendor,
}) => openTagEditor(context, s, t, guess: guess, newVendor: newVendor);

/// Opens the right form for tagging a ledger entry, filled in with the
/// best guess. Nothing changes until you press Save.
Future<void> openTagEditor(
  BuildContext context,
  AppState s,
  Txn t, {
  BizTag? guess,
  BizTagKind? as,
  String? newVendor,
}) {
  final g = guess ?? t.business ?? const BizTag(kind: BizTagKind.vendorPayment);
  final kind = as ?? g.kind;
  final id = '$txnPrefix${t.id}';
  final acc = ledgerBizId(t.accountId);
  final b = s.bizBook;
  final project = b.project(g.projectId);
  switch (kind) {
    case BizTagKind.release:
      return showReleaseEditor(context, s, t, company: g.company);
    case BizTagKind.transfer:
      final rec = b.transfers.where((x) => x.id == id).firstOrNull;
      return showTransferEditor(context, s, transfer: rec);
    case BizTagKind.vendorPayment:
      final line = b.line(g.lineId);
      final gst = g.gstPct != 0
          ? g.gstPct
          : line == null || line.cost == 0
          ? 0.0
          : line.payable / line.cost - 1;
      final tds = g.tdsPct != 0
          ? g.tdsPct
          : b.vendor(g.vendorId)?.defaultTdsPct ?? 0.0;
      return showPaymentEditor(
        context,
        s,
        newVendor: newVendor,
        payment: VendorPayment(
          id: id,
          projectId: g.projectId,
          date: t.date,
          vendorId: g.vendorId ?? '',
          lineId: g.lineId,
          milestone: g.milestone ?? t.description,
          base: baseFromNet(t.amount, gst, tds),
          gstPct: gst,
          tdsPct: tds,
          accountId: acc,
          vendorInvoiceNo: g.docNo,
        ),
      );
    case BizTagKind.receipt:
      final gst = g.gstPct != 0 ? g.gstPct : project?.clientGstPct ?? 0.0;
      final tds = g.tdsPct != 0 ? g.tdsPct : project?.tdsPct ?? 0.0;
      return showReceiptEditor(
        context,
        s,
        receipt: ClientReceipt(
          id: id,
          projectId: g.projectId ?? '',
          date: t.date,
          amount: t.amount,
          accountId: acc,
          description: g.milestone ?? t.description,
          invoiceNo: g.docNo,
          invoiceBase: g.invoiceBase ?? roundRupee(t.amount / (1 + gst - tds)),
          gstPct: gst,
          tdsPct: tds,
        ),
      );
    case BizTagKind.expense:
      return showExpenseEditor(
        context,
        s,
        expense: ProjectExpense(
          id: id,
          projectId: g.projectId ?? '',
          date: t.date,
          item: t.description,
          category: g.expenseCategory,
          amount: t.amount,
          billable: g.billable,
          accountId: acc,
        ),
      );
  }
}

String tagSummary(BusinessBook b, BizTag g) {
  final parts = [
    switch (g.kind) {
      BizTagKind.vendorPayment =>
        b.vendor(g.vendorId)?.name ?? 'Vendor payment',
      BizTagKind.receipt =>
        'From ${b.project(g.projectId)?.client ?? 'client'}',
      BizTagKind.expense => 'Project expense',
      BizTagKind.release => 'From ${g.company ?? 'partner'}',
      BizTagKind.transfer =>
        g.account == null
            ? 'Moved between your accounts'
            : 'Moved with ${b.account(g.account)?.name ?? 'a business account'}',
    },
    ?b.project(g.projectId)?.code,
    ?b.line(g.lineId)?.item,
  ];
  if (g.kind == BizTagKind.vendorPayment && g.projectId == null) {
    parts.add('advance');
  }
  return parts.join(' · ');
}

class ToTagPage extends StatelessWidget {
  const ToTagPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final todo = s.bizTodo;
    final b = s.bizBook;
    final ledgerName = {for (final a in s.book!.accounts) a.id: a.name};
    final noLinks = !s.book!.business.accounts.any(
      (a) => a.ledgerAccountId != null,
    );

    Widget section(
      String title,
      String sub,
      List<Widget> rows, {
      Widget? action,
    }) => rows.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: SectionTitle(title)),
                    ?action,
                  ],
                ),
                muted(sub, size: 13),
                const SizedBox(height: 8),
                listPanel(rows),
              ],
            ),
          );

    String bankLine(Txn t) =>
        '${shortDate(t.date)} · ${t.description} · ${ledgerName[t.accountId] ?? ''}';

    Widget groupRow(SettleGroup g) {
      final n = g.bank.length;
      final when = {
        for (final r in g.records)
          shortDate(switch (r) {
            VendorPayment() => r.date,
            ClientReceipt() => r.date,
            ProjectExpense() => r.date,
            _ => s.today,
          }),
      }.join(', ');
      final tracker = 'Tracker ${money(g.sheetTotal)} ($when)';
      final story = g.bank.isEmpty
          ? '$tracker, not found in your ledger'
          : g.gap == 0
          ? '$tracker = bank ${money(g.bankTotal)}'
                '${n > 1 ? ' in $n payments' : ''}'
          : '$tracker, bank ${money(g.bankTotal)}'
                '${n > 1 ? ' in $n payments' : ''}, '
                '${g.gap > 0 ? '${money(g.gap)} not found' : '${money(-g.gap)} more in the bank'}';
      return Padding(
        key: Key('settle-${g.key}'),
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(g.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
              story,
              style: TextStyle(
                fontSize: 13,
                color: g.gap == 0 ? NColors.muted : NColors.warn,
              ),
            ),
            for (final t in g.bank)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    const Chip2.quiet('Bank'),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        bankLine(t),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    Text(moneyExact(t.amount)),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: () => s.keepAsIs(g),
                  child: const Text('Keep tracker as is'),
                ),
                if (g.gap > 0)
                  OutlinedButton(
                    key: Key('addMissing-${g.key}'),
                    onPressed: () => s.settle(g, addMissing: true),
                    child: Text(
                      g.bank.isEmpty
                          ? 'Add to my ledger'
                          : 'Use bank + add ${money(g.gap)}',
                    ),
                  ),
                if (g.bank.isNotEmpty)
                  FilledButton.tonal(
                    key: Key('useBank-${g.key}'),
                    onPressed: () => s.settle(g),
                    child: const Text("Use the bank's"),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    Widget inboxRow(TagSuggestion x) {
      final t = x.txn;
      return Padding(
        key: Key('inbox-${t.id}'),
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (t.type == TxnType.lent) ...[
                  const Chip2.warn('Lent'),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    bankLine(t),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                Text(
                  moneyExact(t.amount),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              'Looks like: ${x.newVendor != null ? 'Pay ${x.newVendor} (new vendor)${b.project(x.guess.projectId) == null ? '' : ' · ${b.project(x.guess.projectId)!.code}'}' : tagSummary(b, x.guess)}',
              style: const TextStyle(fontSize: 13),
            ),
            muted(x.reason, size: 12),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  key: Key('notBiz-${t.id}'),
                  onPressed: () => s.notBusiness(t.id),
                  child: const Text('Not business'),
                ),
                MenuAnchor(
                  builder: (c, m, _) => TextButton(
                    onPressed: () => m.isOpen ? m.close() : m.open(),
                    child: const Text('Something else...'),
                  ),
                  menuChildren: [
                    for (final (k, label) in [
                      (BizTagKind.vendorPayment, 'Paid a vendor'),
                      (BizTagKind.receipt, 'Money from a client'),
                      (BizTagKind.expense, 'A project expense'),
                    ])
                      MenuItemButton(
                        onPressed: () => openTagEditor(
                          context,
                          s,
                          t,
                          guess: x.guess,
                          as: k,
                          newVendor: x.newVendor,
                        ),
                        child: Text(label),
                      ),
                  ],
                ),
                FilledButton.tonal(
                  key: Key('tag-${t.id}'),
                  onPressed: () => openTagEditor(
                    context,
                    s,
                    t,
                    guess: x.guess,
                    newVendor: x.newVendor,
                  ),
                  child: const Text('Tag'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final exact = todo.exact;
    final differing = todo.differing;

    Widget moveRow(TransferTodo x) {
      final t = x.transfer;
      final m = x.match;
      final p = s.book!.business.project(t.projectId);
      return Padding(
        key: Key('move-${t.id}'),
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${bizAccountName(s.book!, t.fromId)} → '
              '${bizAccountName(s.book!, t.toId)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              [
                shortDate(t.date),
                moneyExact(t.amount),
                ?p?.name,
                if (m == null) 'not in your ledger yet',
              ].join(' · '),
              style: TextStyle(
                fontSize: 13,
                color: m == null ? NColors.warn : NColors.muted,
              ),
            ),
            if (m != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    const Chip2.quiet('Bank'),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        bankLine(m),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    Text(moneyExact(m.amount)),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  key: Key('keepMove-${t.id}'),
                  onPressed: () => s.keepTransfer(x),
                  child: const Text('Keep on business side only'),
                ),
                if (m == null)
                  FilledButton.tonal(
                    key: Key('addMove-${t.id}'),
                    onPressed: () => s.settleTransfer(x),
                    child: const Text('Add to my ledger'),
                  )
                else
                  FilledButton.tonal(
                    key: Key('useMove-${t.id}'),
                    onPressed: () => s.settleTransfer(x, use: true),
                    child: const Text('Same money: use this entry'),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: bizPad(context),
      children: [
        PageHeader(
          'To tag',
          info:
              'Business money through your own accounts is kept once, in '
              'your ledger, with a business tag.',
        ),
        if (noLinks)
          const Panel(
            child: Text(
              'None of the tracker accounts is set as one of your ledger '
              'accounts yet. Open Accounts and set "Same account in my '
              'ledger" on yours (e.g. Bilal - HDFC is your HDFC Bank).',
            ),
          ),
        section(
          'The tracker and the bank disagree',
          'Matched by vendor and project totals, not by date. Pick which '
              'is right; each shows once.',
          [for (final g in differing) groupRow(g)],
        ),
        section(
          'Same money in the tracker and the bank',
          "The bank's entries add up to the tracker's. Using them keeps one "
              'copy, in your ledger, tagged.',
          [for (final g in exact) groupRow(g)],
          action: exact.length < 2
              ? null
              : FilledButton.tonal(
                  key: const Key('useAllExact'),
                  onPressed: s.settleAllExact,
                  child: Text('Use all ${exact.length}'),
                ),
        ),
        section(
          'Moved into or out of your ledger accounts',
          'Money moved between a business account and one you keep in '
              'Personal. Add it to your ledger once, or use the entry you '
              'already typed, so your balance and the business side agree.',
          [for (final x in todo.transfers) moveRow(x)],
        ),
        section(
          'Looks like business, not tagged yet',
          'Entries in your ledger that mention a vendor or a project. Tag '
              'them, or say they are personal.',
          [for (final x in todo.inbox) inboxRow(x)],
        ),
        if (todo.count == 0 && !noLinks)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: EmptyNote('Nothing to tag. Everything is recorded once.'),
          ),
      ],
    );
  }
}

/// On a ledger entry: "This was for business", or its tag with a way to
/// change it or make the entry personal again.
class BusinessTagButton extends StatelessWidget {
  const BusinessTagButton({
    super.key,
    required this.state,
    required this.txn,
    this.closeFirst = false,
  });
  final AppState state;
  final Txn txn;

  /// Inside the entry editor: close it first, so it can't save over the
  /// tag with what it showed before.
  final bool closeFirst;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final t = txn;
    Future<void> openTagEditor(
      BuildContext context,
      AppState s,
      Txn t, {
      BizTag? guess,
      String? newVendor,
    }) async {
      var ctx = context;
      if (closeFirst) {
        final nav = Navigator.of(context);
        ctx = nav.context;
        nav.pop();
      }
      await _openTag(ctx, s, t, guess: guess, newVendor: newVendor);
    }

    Future<void> untag() async {
      if (closeFirst) Navigator.of(context).pop();
      await s.untagTxn(t.id);
    }

    if (t.business == null) {
      final guess = s.bizTodo.inbox.where((x) => x.txn.id == t.id).firstOrNull;
      final partners = t.type == TxnType.income
          ? s.bizBook.partners.values.toList()
          : const <PartnerTerms>[];
      final button = OutlinedButton.icon(
        key: const Key('forBusiness'),
        style: OutlinedButton.styleFrom(foregroundColor: NColors.biz),
        onPressed: () => openTagEditor(
          context,
          s,
          t,
          guess:
              guess?.guess ??
              BizTag(
                kind: t.type.isInflow
                    ? BizTagKind.receipt
                    : BizTagKind.vendorPayment,
              ),
          newVendor: guess?.newVendor,
        ),
        icon: const Icon(Icons.work_outline, size: 18),
        label: Text(
          t.type == TxnType.lent
              ? 'This was for business, not a loan'
              : 'This was for business',
        ),
      );
      if (partners.isEmpty) return button;
      return Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          button,
          for (final p in partners)
            OutlinedButton.icon(
              key: Key('from-${p.company}'),
              style: OutlinedButton.styleFrom(foregroundColor: NColors.biz),
              onPressed: () =>
                  showReleaseEditor(context, s, t, company: p.company),
              icon: const Icon(Icons.call_received, size: 18),
              label: Text('Money from ${p.company}'),
            ),
        ],
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        OutlinedButton.icon(
          key: const Key('editBusinessTag'),
          style: OutlinedButton.styleFrom(foregroundColor: NColors.biz),
          onPressed: () => openTagEditor(context, s, t),
          icon: const Icon(Icons.sell_outlined, size: 18),
          label: const Text('Business details'),
        ),
        TextButton(
          key: const Key('makePersonal'),
          onPressed: untag,
          child: Text(
            t.business!.wasType == TxnType.lent
                ? 'Back to a loan'
                : 'Make personal',
          ),
        ),
      ],
    );
  }
}
