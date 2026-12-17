import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../editors.dart';
import '../entries_sheet.dart';
import '../form_sheet.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

/// Every category: this month's spend, how many entries, and their list.
class CategoriesPage extends StatelessWidget {
  const CategoriesPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final today = state.today;
    final from = DateTime.utc(today.year, today.month);
    final monthSpend = {
      for (final r in spendByCategory(b, from, today, withInvestments: true))
        r.category: r.amount,
    };
    final counts = <String, int>{};
    for (final t in b.txns) {
      final c = t.category;
      if (c != null) counts[c] = (counts[c] ?? 0) + 1;
    }
    final cats = [...b.categories]
      ..sort((a, c) {
        final x = (monthSpend[c.name] ?? 0).compareTo(monthSpend[a.name] ?? 0);
        return x != 0 ? x : a.name.compareTo(c.name);
      });
    final narrow = isNarrow(context);

    return ListView(
      padding: EdgeInsets.all(narrow ? 16 : 24),
      children: [
        PageHeader(
          'Categories',
          subtitle: '${cats.length} categories · tap one to see its entries',
          actions: [
            // Suggestions read every old entry: done on the Mac.
            if (!narrow)
              OutlinedButton.icon(
                key: const Key('suggestCategories'),
                onPressed: () => _suggest(context),
                icon: const Icon(Icons.auto_fix_high, size: 18),
                label: const Text('Suggest better categories'),
              ),
            FilledButton.icon(
              key: const Key('addCategory'),
              onPressed: () async {
                final n = await askText(
                  context,
                  title: 'New category',
                  label: 'Name',
                  action: 'Add',
                );
                if (n != null) await state.addCategory(n);
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add category'),
            ),
          ],
        ),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              for (final c in cats)
                InkWell(
                  key: Key('cat-${c.name}'),
                  onTap: () => showEntries(
                    context,
                    state,
                    title: c.name,
                    txns: [
                      for (final t in b.txns)
                        if (t.category == c.name) t,
                    ],
                    canMove: true,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: NColors.rule)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c.name),
                              Text(
                                '${counts[c.name] ?? 0} entries',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: NColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          monthSpend[c.name] == null
                              ? '-'
                              : '${money(monthSpend[c.name]!)} this month',
                          style: const TextStyle(fontSize: 13),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'More',
                          icon: const Icon(Icons.more_horiz, size: 20),
                          onSelected: (_) async {
                            final n = await askText(
                              context,
                              title: 'Rename ${c.name}',
                              label: 'New name',
                              initial: c.name,
                            );
                            if (n != null) {
                              await state.renameCategory(c.name, n);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'rename',
                              child: Text('Rename (moves its entries)'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _suggest(BuildContext context) async {
    final s = suggestCategoryChanges(state.book!);
    if (s.isEmpty) {
      showMessage(context, 'Nothing to suggest: your categories look clear.');
      return;
    }
    await showFormSheet<void>(
      context,
      _Suggestions(state: state, items: s),
      maxWidth: 680,
    );
  }
}

class _Suggestions extends StatefulWidget {
  const _Suggestions({required this.state, required this.items});
  final AppState state;
  final List<({Txn txn, String to})> items;

  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  late final picked = {for (final i in widget.items) i.txn.id};

  Future<void> approve() async {
    final byTarget = <String, List<String>>{};
    for (final i in widget.items) {
      if (picked.contains(i.txn.id)) (byTarget[i.to] ??= []).add(i.txn.id);
    }
    for (final e in byTarget.entries) {
      await widget.state.moveToCategory(e.value, e.key);
    }
    if (mounted) {
      Navigator.of(context).pop();
      showMessage(context, 'Moved ${picked.length} entries');
    }
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Suggested categories',
    subtitle:
        '${widget.items.length} older entries fit a clearer category. Untick any you want to keep as they are.',
    fields: [
      for (final i in widget.items)
        CheckboxListTile(
          dense: true,
          value: picked.contains(i.txn.id),
          onChanged: (v) => setState(
            () => v == true ? picked.add(i.txn.id) : picked.remove(i.txn.id),
          ),
          title: Text(i.txn.description),
          subtitle: Text(
            '${shortDate(i.txn.date)} · ${moneyExact(i.txn.amount)} · '
            '${i.txn.category ?? 'No category'} → ${i.to}',
          ),
        ),
    ],
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Not now'),
      ),
      FilledButton(
        onPressed: picked.isEmpty ? null : approve,
        child: Text('Move ${picked.length}'),
      ),
    ],
  );
}
