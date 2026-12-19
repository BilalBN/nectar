import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../business/inbox.dart';
import '../entry_editor.dart';
import '../format.dart';
import '../theme.dart';
import '../txn_row.dart';
import '../widgets.dart';
import '../attachments.dart';
import 'regular_page.dart';

class LedgerPage extends StatefulWidget {
  const LedgerPage({super.key, required this.state});
  final AppState state;

  @override
  State<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends State<LedgerPage> {
  final search = TextEditingController();
  (int, int)? month; // null = all months
  String? entity;
  String? accountId;
  TxnType? type;
  bool claimOnly = false;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    final t = state.today;
    month = (t.year, t.month);
    // Opening an entry from Home: show its month.
    final sel = state.book!.txns
        .where((x) => x.id == state.selectedTxnId)
        .firstOrNull;
    if (sel != null) month = (sel.date.year, sel.date.month);
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  /// What the search found, when there's a search.
  SearchResult<Txn>? found;

  /// Why a "might be what you meant" entry was shown.
  final Map<String, List<String>> why = {};

  /// Where the close matches start in the list (null: none).
  int? maybeFrom;

  bool _keep(Txn t, {bool byMonth = true}) {
    if (byMonth &&
        month != null &&
        (t.date.year != month!.$1 || t.date.month != month!.$2)) {
      return false;
    }
    if (entity != null) {
      final e = (t.entity == null || t.entity!.isEmpty)
          ? 'Personal'
          : t.entity!;
      if (normalizeName(e) != normalizeName(entity!)) return false;
    }
    if (accountId != null &&
        t.accountId != accountId &&
        t.toAccountId != accountId) {
      return false;
    }
    if (type != null && t.type != type) return false;
    if (claimOnly && t.claim != Claim.toClaim) return false;
    return true;
  }

  List<Txn> _filtered(NectarBook b) {
    final q = search.text.trim();
    why.clear();
    maybeFrom = null;
    if (q.isNotEmpty) {
      // A search looks through every month; exact matches come first.
      final r = searchTxns(b, q, today: state.today);
      found = r;
      final exact = [
        for (final h in r.exact)
          if (_keep(h.item, byMonth: false)) h.item,
      ];
      final maybe = [
        for (final h in r.maybe)
          if (_keep(h.item, byMonth: false)) h.item,
      ];
      for (final h in r.maybe) {
        why[h.item.id] = h.why;
      }
      if (maybe.isNotEmpty) maybeFrom = exact.length;
      return [...exact, ...maybe];
    }
    found = null;
    // Same-day entries: the one added last shows first.
    final order = {for (var i = 0; i < b.txns.length; i++) b.txns[i].id: i};
    return b.txns.where(_keep).toList()..sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : order[b.id]!.compareTo(order[a.id]!);
    });
  }

  List<(int, int)> _months(NectarBook b) {
    final set = <(int, int)>{
      for (final t in b.txns) (t.date.year, t.date.month),
      (state.today.year, state.today.month),
    };
    return set.toList()
      ..sort((a, b) => (b.$1 * 12 + b.$2).compareTo(a.$1 * 12 + a.$2));
  }

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final rows = _filtered(b);
    final out = rows
        .where((t) => t.type.isOutflow && t.type != TxnType.transfer)
        .fold<int>(0, (s, t) => s + t.amount);
    final inn = rows
        .where((t) => t.type.isInflow)
        .fold<int>(0, (s, t) => s + t.amount);
    final selected = b.txns
        .where((t) => t.id == state.selectedTxnId)
        .firstOrNull;

    final narrow = isNarrow(context);
    final pad = narrow ? 16.0 : 24.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, pad, pad, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            found != null
                ? 'Ledger · search, all months'
                : month == null
                ? 'Ledger · all months'
                : 'Ledger · ${monthTitle(month!.$1, month!.$2)}',
            subtitle:
                '${rows.length} entries · out ${money(out)} · in ${money(inn)}',
            actions: [],
          ),
          _filters(b, narrow),
          const SizedBox(height: 12),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Panel(
                    padding: EdgeInsets.zero,
                    child: rows.isEmpty
                        ? const Center(
                            child: EmptyNote('No entries match these filters.'),
                          )
                        : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final row = TxnRow(
                                key: ValueKey(rows[i].id),
                                txn: rows[i],
                                book: b,
                                selected: rows[i].id == state.selectedTxnId,
                                // On a phone, tap opens the entry to edit.
                                onTap: narrow
                                    ? () => _edit(rows[i])
                                    : () => state.select(rows[i].id),
                              );
                              final reasons = why[rows[i].id] ?? const [];
                              final head = found == null
                                  ? null
                                  : i == 0 && maybeFrom != 0
                                  ? (maybeFrom == null ? null : 'Exact matches')
                                  : i == maybeFrom
                                  ? 'Might be what you meant'
                                  : null;
                              if (head == null && reasons.isEmpty) return row;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (head != null)
                                    Container(
                                      color: NColors.field,
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        8,
                                        16,
                                        8,
                                      ),
                                      child: Text(
                                        head,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: NColors.muted,
                                        ),
                                      ),
                                    ),
                                  row,
                                  if (reasons.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        0,
                                        16,
                                        8,
                                      ),
                                      child: Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          for (final w in reasons)
                                            Chip2(
                                              w,
                                              fg: NColors.biz,
                                              bg: NColors.bizTint,
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                  ),
                ),
                if (selected != null && !narrow) ...[
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 320,
                    child: _Detail(state: state, txn: selected),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: narrow ? 8 : 24),
        ],
      ),
    );
  }

  Future<void> _edit(Txn t) => editEntry(context, state, t);

  Widget _filters(NectarBook b, bool narrow) {
    Widget drop<T>(
      String hint,
      T? value,
      Map<T, String> options,
      ValueChanged<T?> onChanged,
    ) => SizedBox(
      width: narrow ? (MediaQuery.sizeOf(context).width - 40) / 2 : 180,
      child: DropdownButtonFormField<T?>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: hint),
        items: [
          DropdownMenuItem(
            value: null,
            child: Text('All', style: TextStyle(color: NColors.muted)),
          ),
          for (final e in options.entries)
            DropdownMenuItem(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => onChanged(v)),
      ),
    );

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: narrow ? MediaQuery.sizeOf(context).width - 32 : 320,
          child: TextField(
            key: const Key('search'),
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Search',
              hintText: 'lunch · 10k mahesh · hostinger nov',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => setState(search.clear),
                    ),
            ),
          ),
        ),
        for (final u in found?.query.understood ?? const <Understood>[])
          InputChip(
            key: Key('understood-${u.label}'),
            label: Text(u.label),
            avatar: const Icon(Icons.auto_awesome, size: 14),
            onDeleted: () => setState(() {
              search.text = withoutPart(search.text, u);
            }),
          ),
        if (found == null)
          drop<(int, int)>('Month', month, {
            for (final m in _months(b)) m: monthTitle(m.$1, m.$2),
          }, (v) => month = v),
        if (!narrow)
          drop<String>('Company', entity, {
            for (final e in b.entities) e: e,
          }, (v) => entity = v),
        if (!narrow)
          drop<String>('Account', accountId, {
            for (final a in b.accounts) a.id: a.name,
          }, (v) => accountId = v),
        if (!narrow)
          drop<TxnType>('Type', type, {
            for (final t in TxnType.values) t: t.label,
          }, (v) => type = v),
        if (!narrow)
          FilterChip(
            label: const Text('To claim'),
            selected: claimOnly,
            onSelected: (v) => setState(() => claimOnly = v),
          ),
      ],
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.state, required this.txn});
  final AppState state;
  final Txn txn;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final t = txn;
    Widget row(String k, String? v) => v == null || v.isEmpty
        ? const SizedBox.shrink()
        : Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: NColors.rule)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 90,
                  child: Text(
                    k,
                    style: TextStyle(fontSize: 13, color: NColors.muted),
                  ),
                ),
                Expanded(
                  child: Text(
                    v,
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          );

    return SingleChildScrollView(
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${t.type.label} · ${shortDate(t.date)}',
                    style: TextStyle(fontSize: 12, color: NColors.muted),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => state.select(null),
                ),
              ],
            ),
            Text(
              t.description.isEmpty ? t.type.label : t.description,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              moneyExact(t.amount),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            row(
              t.type == TxnType.transfer ? 'From' : 'Account',
              b.account(t.accountId)?.name,
            ),
            row('To', b.account(t.toAccountId)?.name),
            row('Category', t.category),
            row(
              'Company',
              t.type == TxnType.transfer ? null : (t.entity ?? 'Personal'),
            ),
            row('Claim', t.claim == Claim.none ? null : t.claim.label),
            row('Party', b.party(t.partyId)?.name),
            row(
              'Business',
              t.business == null
                  ? null
                  : tagSummary(state.bizBook, t.business!),
            ),
            row('Notes', t.notes),
            row('From sheet', t.sheetRef),
            if (t.type != TxnType.transfer) ...[
              const SizedBox(height: 10),
              BusinessTagButton(state: state, txn: t),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                RecurringLink(state: state, txn: t),
                SpendSwitch(state: state, txn: t),
              ],
            ),
            const SizedBox(height: 12),
            FilesStrip(state: state, owner: 'txn:${t.id}'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('editEntry'),
                    onPressed: () => EntryEditor.show(
                      context,
                      state: state,
                      draft: state.draftFromTxn(t),
                      title: 'Edit entry',
                      onSave: (d) => state.saveDraft(d, editingId: t.id),
                      onDelete: () => state.deleteTxn(t.id),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a saved entry to change it, with its business tag, regular
/// payment, monthly-spend switch and bills.
Future<void> editEntry(BuildContext context, AppState state, Txn t) =>
    EntryEditor.show(
      context,
      state: state,
      draft: state.draftFromTxn(t),
      title: 'Edit entry',
      onSave: (d) => state.saveDraft(d, editingId: t.id),
      onDelete: () => state.deleteTxn(t.id),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (t.type != TxnType.transfer)
            BusinessTagButton(state: state, txn: t, closeFirst: true),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              RecurringLink(state: state, txn: t),
              SpendSwitch(state: state, txn: t),
            ],
          ),
          const SizedBox(height: 12),
          FilesStrip(state: state, owner: 'txn:${t.id}'),
        ],
      ),
    );
