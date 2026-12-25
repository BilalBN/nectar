import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../platform/claims_pdf.dart';
import '../../state/app_state.dart';
import '../form_sheet.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

/// How far back the Settled list goes.
enum _Back { three, year, all, custom }

/// Everything you can claim back: a tab per company, and inside it the
/// claims by stage (To claim, Claimed, Settled), with a PDF to send.
class ClaimsPage extends StatefulWidget {
  const ClaimsPage({super.key, required this.state});
  final AppState state;

  @override
  State<ClaimsPage> createState() => _ClaimsPageState();
}

class _ClaimsPageState extends State<ClaimsPage> {
  String? company;
  Claim? stage;
  final picked = <String>{};

  // Settled: how far back, words to look for, which months are open.
  var back = _Back.three;
  DateTimeRange? custom;
  final search = TextEditingController();
  final open = <String>{};

  AppState get s => widget.state;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = claimsByCompany(s.book!);
    final narrow = isNarrow(context);
    final outstanding = all.fold<Paise>(0, (t, g) => t + g.outstanding);
    if (all.isEmpty) {
      return ListView(
        padding: EdgeInsets.all(narrow ? 16 : 24),
        children: const [
          PageHeader('Claims', subtitle: 'Nothing to claim back'),
          Panel(
            child: EmptyNote(
              'Mark a company expense "To claim" and it shows here.',
            ),
          ),
        ],
      );
    }
    final g = all.firstWhere(
      (x) => x.heading == company,
      orElse: () => all.first,
    );
    final count = {
      for (final st in _stages)
        st: g.entries.where((e) => e.txn.claim == st).length,
    };
    final st =
        stage ??
        (count[Claim.toClaim]! > 0
            ? Claim.toClaim
            : count[Claim.claimed]! > 0
            ? Claim.claimed
            : Claim.received);

    return ListView(
      key: const Key('claimsList'),
      padding: EdgeInsets.all(narrow ? 16 : 24),
      children: [
        PageHeader(
          'Claims',
          subtitle: '${money(outstanding)} to come back from all companies',
        ),
        // A tab per company.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final x in all)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('company-${x.heading}'),
                    selected: x.heading == g.heading,
                    label: Text(
                      x.outstanding > 0
                          ? '${x.heading} · ${money(x.outstanding)}'
                          : x.heading,
                    ),
                    onSelected: (_) => setState(() {
                      company = x.heading;
                      stage = null;
                      picked.clear();
                    }),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _summary(context, g),
        const SizedBox(height: 12),
        // The stages inside this company.
        SegmentedButton<Claim>(
          key: const Key('claimStages'),
          showSelectedIcon: false,
          segments: [
            for (final x in _stages)
              ButtonSegment(value: x, label: Text('${x.stage} (${count[x]})')),
          ],
          selected: {st},
          onSelectionChanged: (v) => setState(() {
            stage = v.single;
            picked.clear();
          }),
        ),
        const SizedBox(height: 12),
        if (st == Claim.received)
          ..._settled(context, g)
        else
          _open(context, g, st),
      ],
    );
  }

  static const _stages = [Claim.toClaim, Claim.claimed, Claim.received];

  /// What this company owes back, at a glance, and paying it.
  Widget _summary(BuildContext context, CompanyClaims g) {
    final byCompany = g.byCompany();
    return Panel(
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
              if (g.received > 0) 'Settled ${money(g.received)}',
              if (byCompany.length > 1)
                for (final e in byCompany.entries) '${e.key} ${money(e.value)}',
              if (g.owed != null)
                'Dues says ${g.owed! >= 0 ? 'owes you' : 'you owe'} ${money(g.owed!.abs())}',
            ].join(' · '),
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            key: const Key('recordClaimPayment'),
            onPressed: () => _recordPayment(context, g, picked),
            child: Text(
              picked.isEmpty
                  ? 'Record a payment from ${g.heading}…'
                  : 'Record payment for ${picked.length} ticked…',
            ),
          ),
        ],
      ),
    );
  }

  /// To claim or Claimed: the whole list, to tick and move along.
  Widget _open(BuildContext context, CompanyClaims g, Claim st) {
    final entries = g.entries.where((e) => e.txn.claim == st).toList()
      ..sort((a, b) => b.txn.date.compareTo(a.txn.date));
    if (entries.isEmpty) {
      return Panel(
        child: EmptyNote(
          st == Claim.toClaim
              ? 'Nothing waiting to be claimed from ${g.heading}.'
              : 'Nothing claimed and waiting for payment.',
        ),
      );
    }
    final ids = {for (final e in entries) e.txn.id};
    final mine = picked.intersection(ids);
    final total = entries.fold<Paise>(0, (t, e) => t + e.txn.toClaimBack);
    return Panel(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${entries.length} · ${money(total)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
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
                if (st == Claim.toClaim)
                  OutlinedButton(
                    onPressed: mine.isEmpty
                        ? null
                        : () async {
                            await s.setClaimStage(mine, Claim.claimed);
                            setState(() => picked.removeAll(mine));
                          },
                    child: Text(
                      mine.isEmpty
                          ? 'Mark claimed'
                          : 'Mark ${mine.length} claimed',
                    ),
                  )
                else
                  OutlinedButton(
                    onPressed: mine.isEmpty
                        ? null
                        : () async {
                            await s.setClaimStage(mine, Claim.received);
                            setState(() => picked.removeAll(mine));
                          },
                    child: Text(
                      mine.isEmpty
                          ? 'Mark settled'
                          : 'Mark ${mine.length} settled',
                    ),
                  ),
                _moveMenu(mine),
                OutlinedButton.icon(
                  key: const Key('exportClaims'),
                  onPressed: () => _pdf(
                    context,
                    g,
                    mine.isEmpty
                        ? entries
                        : [
                            for (final e in entries)
                              if (mine.contains(e.txn.id)) e,
                          ],
                    st.stage,
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                  label: Text(
                    mine.isEmpty ? 'PDF' : 'PDF of ${mine.length} ticked',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (final e in entries) _row(e, g),
        ],
      ),
    );
  }

  /// Settled: by month, newest first; the last 3 months unless you ask.
  List<Widget> _settled(BuildContext context, CompanyClaims g) {
    final t = s.today;
    final (from, to) = switch (back) {
      _Back.three => (DateTime.utc(t.year, t.month - 2), null),
      _Back.year => (DateTime.utc(t.year), null),
      _Back.all => (null, null),
      _Back.custom => (
        custom == null ? null : dateOnly(custom!.start),
        custom == null ? null : dateOnly(custom!.end),
      ),
    };
    final words = search.text.trim().toLowerCase();
    bool matches(ClaimEntry e) {
      if (words.isEmpty) return true;
      final x = e.txn;
      return [
        x.description,
        x.category ?? '',
        x.notes ?? '',
        e.company,
        s.book!.account(x.accountId)?.name ?? '',
        amountInput(x.toClaimBack),
      ].join(' ').toLowerCase().contains(words);
    }

    final settled = g.entries.where((e) => e.txn.claim == Claim.received);
    final shown = [
      for (final e in settled)
        if ((from == null || !dateOnly(e.txn.date).isBefore(from)) &&
            (to == null || !dateOnly(e.txn.date).isAfter(to)) &&
            matches(e))
          e,
    ]..sort((a, b) => b.txn.date.compareTo(a.txn.date));
    final older = settled.length - shown.length;
    final months = <String, List<ClaimEntry>>{};
    for (final e in shown) {
      final d = e.txn.date;
      (months['${d.year}-${d.month.toString().padLeft(2, '0')}'] ??= []).add(e);
    }
    final total = shown.fold<Paise>(0, (t, e) => t + e.txn.toClaimBack);

    return [
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('settledSearch'),
              controller: search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search, size: 18),
                hintText: 'Search settled claims',
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (b, label) in [
                  (_Back.three, 'Last 3 months'),
                  (_Back.year, 'This year'),
                  (_Back.all, 'All'),
                  (_Back.custom, 'Choose dates…'),
                ])
                  ChoiceChip(
                    key: Key('settled-${b.name}'),
                    label: Text(label),
                    selected: back == b,
                    onSelected: (_) async {
                      if (b == _Back.custom) {
                        final r = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                          initialDateRange: custom,
                        );
                        if (r == null) return;
                        custom = r;
                      }
                      setState(() => back = b);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${shown.length} settled · ${money(total)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (shown.isNotEmpty)
                  OutlinedButton.icon(
                    key: const Key('exportClaims'),
                    onPressed: () => _pdf(context, g, shown, 'Settled'),
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                    label: const Text('PDF'),
                  ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (shown.isEmpty)
        Panel(
          child: EmptyNote(
            words.isEmpty
                ? 'Nothing settled in this time.'
                : 'No settled claims match "${search.text.trim()}".',
          ),
        ),
      for (final m in months.entries) ...[
        _month(m.key, m.value, g, first: m.key == months.keys.first),
        const SizedBox(height: 8),
      ],
      if (older > 0 && back == _Back.three && words.isEmpty)
        Center(
          child: TextButton(
            key: const Key('settledOlder'),
            onPressed: () => setState(() => back = _Back.all),
            child: Text('Show $older older'),
          ),
        ),
    ];
  }

  /// One month of settled claims: its count and total, opened on tap.
  Widget _month(
    String key,
    List<ClaimEntry> entries,
    CompanyClaims g, {
    required bool first,
  }) {
    final y = int.parse(key.substring(0, 4)), m = int.parse(key.substring(5));
    final total = entries.fold<Paise>(0, (t, e) => t + e.txn.toClaimBack);
    final isOpen = open.contains(key) || (first && !open.contains('-$key'));
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            key: Key('settledMonth-$key'),
            title: Text(
              monthTitle(y, m),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${entries.length} ${entries.length == 1 ? 'claim' : 'claims'}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  money(total),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Icon(isOpen ? Icons.expand_less : Icons.expand_more),
              ],
            ),
            onTap: () => setState(() {
              if (isOpen) {
                open.remove(key);
                if (first) open.add('-$key');
              } else {
                open.add(key);
                open.remove('-$key');
              }
            }),
          ),
          if (isOpen)
            for (final e in entries) _row(e, g),
        ],
      ),
    );
  }

  Widget _row(ClaimEntry e, CompanyClaims g) {
    final t = e.txn;
    return CheckboxListTile(
      key: Key('claim-${t.id}'),
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      value: picked.contains(t.id),
      onChanged: (v) =>
          setState(() => v == true ? picked.add(t.id) : picked.remove(t.id)),
      title: Text(t.description),
      subtitle: Text(
        [
          shortDate(t.date),
          if (e.company != g.heading) e.company,
          s.book!.account(t.accountId)?.name ?? '',
          if (t.claimAmount != null) 'bill ${moneyExact(t.amount)}',
        ].join(' · '),
      ),
      secondary: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            moneyExact(t.toClaimBack),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          _stage(t),
        ],
      ),
    );
  }

  Widget _moveMenu(Set<String> mine) => PopupMenuButton<Claim>(
    key: const Key('moveClaims'),
    enabled: mine.isNotEmpty,
    tooltip: 'Move the ticked claims to another stage',
    onSelected: (st) async {
      await s.setClaimStage(mine, st);
      setState(() => picked.removeAll(mine));
    },
    itemBuilder: (_) => [
      for (final st in _stages)
        PopupMenuItem(
          value: st,
          child: Text('Mark ${mine.length} ${st.stage}'),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Text(
        'Other stage…',
        style: TextStyle(
          color: mine.isEmpty ? NColors.muted : NColors.accent,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
  );

  Future<void> _pdf(
    BuildContext context,
    CompanyClaims g,
    List<ClaimEntry> entries,
    String what,
  ) {
    final sorted = [...entries]
      ..sort((a, b) => a.txn.date.compareTo(b.txn.date));
    final period = sorted.isEmpty
        ? ''
        : '${fullDate(sorted.first.txn.date)} to ${fullDate(sorted.last.txn.date)}';
    return exportClaimsPdf(
      context,
      groups: [CompanyClaims(g.heading, sorted, party: g.party, owed: g.owed)],
      title: '${g.heading} claims: $what',
      period: period,
      state: s,
    );
  }

  /// This claim's stage; tap to move it.
  Widget _stage(Txn t) => PopupMenuButton<Claim>(
    key: Key('stage-${t.id}'),
    tooltip: 'Change the stage',
    onSelected: (st) => s.setClaimStage([t.id], st),
    itemBuilder: (_) => [
      for (final st in [Claim.toClaim, Claim.claimed, Claim.received])
        CheckedPopupMenuItem(
          value: st,
          checked: t.claim == st,
          child: Text(st.stage),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.only(top: 2),
      child: switch (t.claim) {
        Claim.received => const Chip2.good('Settled'),
        Claim.claimed => const Chip2.info('Claimed'),
        _ => const Chip2.warn('To claim'),
      },
    ),
  );

  Future<void> _recordPayment(
    BuildContext context,
    CompanyClaims g,
    Set<String> ticked,
  ) async {
    final b = s.book!;
    final tickedTotal = g.entries
        .where((e) => ticked.contains(e.txn.id))
        .fold<Paise>(0, (t, e) => t + e.txn.toClaimBack);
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
                title: Text('Mark the ${ticked.length} ticked claims settled'),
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
