import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../platform/claims_pdf.dart';
import '../../state/app_state.dart';
import '../form_sheet.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

enum _Range { all, thisMonth, lastMonth, custom }

/// Everything you can claim back, by company, with a PDF to send.
class ClaimsPage extends StatefulWidget {
  const ClaimsPage({super.key, required this.state});
  final AppState state;

  @override
  State<ClaimsPage> createState() => _ClaimsPageState();
}

class _ClaimsPageState extends State<ClaimsPage> {
  var range = _Range.all;
  DateTimeRange? custom;
  var stages = {Claim.toClaim, Claim.claimed};
  final picked = <String>{};

  AppState get s => widget.state;

  (DateTime?, DateTime?) get dates {
    final t = s.today;
    return switch (range) {
      _Range.all => (null, null),
      _Range.thisMonth => (DateTime.utc(t.year, t.month), t),
      _Range.lastMonth => (
        DateTime.utc(t.year, t.month - 1),
        DateTime.utc(t.year, t.month, 0),
      ),
      _Range.custom => (
        custom == null ? null : dateOnly(custom!.start),
        custom == null ? null : dateOnly(custom!.end),
      ),
    };
  }

  String get rangeText {
    final (f, e) = dates;
    if (f == null && e == null) return 'All dates';
    return '${fullDate(f!)} to ${fullDate(e!)}';
  }

  @override
  Widget build(BuildContext context) {
    final (from, to) = dates;
    final groups = claimsByCompany(s.book!, from: from, to: to, stages: stages);
    final narrow = isNarrow(context);
    final outstanding = groups.fold<Paise>(0, (t, g) => t + g.outstanding);

    return ListView(
      padding: EdgeInsets.all(narrow ? 16 : 24),
      children: [
        PageHeader(
          'Claims',
          subtitle: '${money(outstanding)} to come back · $rangeText',
          actions: [
            FilledButton.icon(
              key: const Key('exportClaims'),
              onPressed: groups.isEmpty
                  ? null
                  : () => exportClaimsPdf(
                      context,
                      groups: groups,
                      title: 'Claims',
                      period: rangeText,
                      state: s,
                    ),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('Export PDF'),
            ),
          ],
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (r, label) in [
              (_Range.all, 'All dates'),
              (_Range.thisMonth, 'This month'),
              (_Range.lastMonth, 'Last month'),
              (_Range.custom, 'Choose dates…'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: range == r,
                onSelected: (_) async {
                  if (r == _Range.custom) {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                      initialDateRange: custom,
                    );
                    if (picked == null) return;
                    custom = picked;
                  }
                  setState(() => range = r);
                },
              ),
            const SizedBox(width: 8),
            for (final (st, label) in [
              (Claim.toClaim, 'To claim'),
              (Claim.claimed, 'Claimed'),
              (Claim.received, 'Received'),
            ])
              FilterChip(
                label: Text(label),
                selected: stages.contains(st),
                onSelected: (v) => setState(() {
                  v ? stages.add(st) : stages.remove(st);
                  if (stages.isEmpty) stages.add(st);
                }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (groups.isEmpty)
          const Panel(child: EmptyNote('Nothing to claim in this view.')),
        for (final g in groups) ...[
          _company(context, g),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _company(BuildContext context, CompanyClaims g) {
    final ids = {for (final e in g.entries) e.txn.id};
    final mine = picked.intersection(ids);
    final byCompany = g.byCompany();
    return Panel(
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Chip2.entity(g.heading),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${money(g.outstanding)} to come back',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    'To claim ${money(g.toClaim)}',
                    'Claimed ${money(g.claimed)}',
                    if (g.received > 0) 'Received ${money(g.received)}',
                    if (byCompany.length > 1)
                      for (final e in byCompany.entries)
                        '${e.key} ${money(e.value)}',
                    if (g.owed != null)
                      'Dues says ${g.owed! >= 0 ? 'owes you' : 'you owe'} ${money(g.owed!.abs())}',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: NColors.muted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => setState(
                        () => mine.length == ids.length
                            ? picked.removeAll(ids)
                            : picked.addAll(ids),
                      ),
                      child: Text(
                        mine.length == ids.length ? 'Untick all' : 'Tick all',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: mine.isEmpty
                          ? null
                          : () async {
                              await s.setClaimStage(mine, Claim.claimed);
                              setState(() => picked.removeAll(mine));
                            },
                      child: Text('Mark ${mine.length} claimed'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => _recordPayment(context, g, mine),
                      child: const Text('Record payment…'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => exportClaimsPdf(
                        context,
                        groups: [g],
                        title: '${g.heading} claims',
                        period: rangeText,
                        state: s,
                      ),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                      label: const Text('PDF'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          for (final e in g.entries)
            CheckboxListTile(
              key: Key('claim-${e.txn.id}'),
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: picked.contains(e.txn.id),
              onChanged: (v) => setState(
                () =>
                    v == true ? picked.add(e.txn.id) : picked.remove(e.txn.id),
              ),
              title: Text(e.txn.description),
              subtitle: Text(
                [
                  shortDate(e.txn.date),
                  if (e.company != g.heading) e.company,
                  s.book!.account(e.txn.accountId)?.name ?? '',
                  e.txn.claim.label,
                ].join(' · '),
              ),
              secondary: Text(
                moneyExact(e.txn.amount),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _recordPayment(
    BuildContext context,
    CompanyClaims g,
    Set<String> ticked,
  ) async {
    final b = s.book!;
    final tickedTotal = g.entries
        .where((e) => ticked.contains(e.txn.id))
        .fold<Paise>(0, (t, e) => t + e.txn.amount);
    final amount = TextEditingController(
      text: ((ticked.isEmpty ? g.outstanding : tickedTotal) / 100)
          .toStringAsFixed(2),
    );
    var account = b.accounts
        .where((a) => !a.isCard && !a.archived)
        .firstOrNull
        ?.id;
    var markReceived = ticked.isNotEmpty;
    final ok = await showFormSheet<bool>(
      context,
      StatefulBuilder(
        builder: (context, set) => FormSheet(
          title: '${g.heading} paid you back',
          subtitle:
              'Adds the money coming in (Got back, in Dues) on ${fullDate(s.today)}.',
          fields: [
            LabeledField(label: 'Amount (₹)', controller: amount, number: true),
            LabeledPicker<String?>(
              label: 'Into account',
              value: account,
              items: {
                for (final a in b.accounts.where(
                  (a) => !a.isCard && !a.archived,
                ))
                  a.id: a.name,
              },
              onChanged: (v) => set(() => account = v),
            ),
            if (ticked.isNotEmpty)
              CheckboxListTile(
                value: markReceived,
                onChanged: (v) => set(() => markReceived = v ?? false),
                title: Text('Mark the ${ticked.length} ticked claims received'),
              ),
          ],
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final v = evaluateArithmetic(amount.text.replaceAll(',', ''));
    if (ok != true || v == null || account == null) return;
    await s.recordClaimPayment(
      heading: g.heading,
      accountId: account!,
      amount: rupeesToPaise(v),
      date: s.today,
      claimIds: markReceived ? ticked : const [],
    );
    setState(() => picked.removeAll(ticked));
    if (context.mounted) showMessage(context, 'Payment recorded');
  }
}
