import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../entry_editor.dart';
import '../format.dart';
import '../theme.dart';
import '../txn_row.dart';
import '../widgets.dart';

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

  List<Txn> _filtered(NectarBook b) {
    final q = search.text.trim().toLowerCase();
    // Same-day entries: the one added last shows first.
    final order = {for (var i = 0; i < b.txns.length; i++) b.txns[i].id: i};
    final out =
        b.txns.where((t) {
          if (month != null &&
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
          if (q.isNotEmpty) {
            final hay = [
              t.description,
              t.category ?? '',
              t.entity ?? '',
              b.account(t.accountId)?.name ?? '',
              b.party(t.partyId)?.name ?? '',
              amountInput(t.amount),
            ].join(' ').toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        }).toList()..sort((a, b) {
          final c = b.date.compareTo(a.date);
          return c != 0 ? c : order[b.id]!.compareTo(order[a.id]!);
        });
    return out;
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
            month == null
                ? 'Ledger · all months'
                : 'Ledger · ${monthTitle(month!.$1, month!.$2)}',
            subtitle:
                '${rows.length} entries · out ${money(out)} · in ${money(inn)}',
            actions: [
              if (!narrow)
                FilledButton.icon(
                  key: const Key('newEntry'),
                  onPressed: () => EntryEditor.show(
                    context,
                    state: state,
                    draft: Draft(text: '', date: state.today),
                    onSave: state.saveDraft,
                  ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('New entry'),
                ),
            ],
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
                            itemBuilder: (_, i) => TxnRow(
                              key: ValueKey(rows[i].id),
                              txn: rows[i],
                              book: b,
                              selected: rows[i].id == state.selectedTxnId,
                              // On a phone, tap opens the entry to edit.
                              onTap: narrow
                                  ? () => _edit(rows[i])
                                  : () => state.select(rows[i].id),
                            ),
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

  Future<void> _edit(Txn t) => EntryEditor.show(
    context,
    state: state,
    draft: state.draftFromTxn(t),
    title: 'Edit entry',
    onSave: (d) => state.saveDraft(d, editingId: t.id),
    onDelete: () => state.deleteTxn(t.id),
  );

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
            child: Text('All', style: const TextStyle(color: NColors.muted)),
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
          width: narrow ? (MediaQuery.sizeOf(context).width - 40) / 2 : 220,
          child: TextField(
            key: const Key('search'),
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Search',
              prefixIcon: Icon(Icons.search, size: 18),
            ),
          ),
        ),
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
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: NColors.rule)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 90,
                  child: Text(
                    k,
                    style: const TextStyle(fontSize: 13, color: NColors.muted),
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

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${t.type.label} · ${shortDate(t.date)}',
                  style: const TextStyle(fontSize: 12, color: NColors.muted),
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
          row('Notes', t.notes),
          row('From sheet', t.sheetRef),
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
    );
  }
}
