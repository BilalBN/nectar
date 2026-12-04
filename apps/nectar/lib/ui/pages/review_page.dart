import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../entry_editor.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

/// Rows that didn't pass the checks. Nothing here counts towards balances
/// until it is fixed.
class ReviewPage extends StatelessWidget {
  const ReviewPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final items = state.book!.review;
    final narrow = isNarrow(context);
    return ListView(
      padding: EdgeInsets.all(isNarrow(context) ? 16 : 24),
      children: [
        const PageHeader(
          'Needs review',
          subtitle:
              'These entries don’t count towards balances until they’re fixed.',
        ),
        if (items.isEmpty)
          const Panel(child: EmptyNote('All clear — nothing waiting.')),
        for (final item in items) ...[
          Panel(
            child: Flex(
              direction: narrow ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: narrow
                  ? CrossAxisAlignment.stretch
                  : CrossAxisAlignment.start,
              children: [
                _grow(
                  narrow,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Chip2.quiet(item.raw.ref ?? item.source),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              [
                                if (item.raw.date != null)
                                  shortDate(item.raw.date!),
                                item.raw.type ?? '?',
                                item.raw.description ?? '',
                              ].where((s) => s.isNotEmpty).join(' · '),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (item.raw.amount != null)
                            moneyExact(rupeesToPaise(item.raw.amount!)),
                          if (item.raw.account != null) item.raw.account!,
                          if (item.raw.toAccount != null)
                            '→ ${item.raw.toAccount}',
                        ].join(' · '),
                        style: const TextStyle(
                          fontSize: 12,
                          color: NColors.muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final i in item.issues)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline,
                                size: 14,
                                color: NColors.warn,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  i.message,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: NColors.warn,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12, height: 8),
                if (narrow)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: _buttons(context, item),
                  )
                else
                  ..._buttons(context, item),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _grow(bool narrow, Widget child) =>
      narrow ? child : Expanded(child: child);

  List<Widget> _buttons(BuildContext context, ReviewItem item) => [
    TextButton(
      onPressed: () async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Discard this row?'),
            content: const Text(
              'It won’t be imported. The sheet itself isn’t changed.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Discard'),
              ),
            ],
          ),
        );
        if (ok == true) await state.dismissReview(item.id);
      },
      child: const Text('Discard'),
    ),
    const SizedBox(width: 6),
    FilledButton(
      key: Key('fix-${item.id}'),
      onPressed: () => EntryEditor.show(
        context,
        state: state,
        draft: state.draftFromReview(item),
        title: 'Fix ${item.raw.ref ?? 'entry'}',
        saveLabel: 'Import entry',
        onSave: (d) => state.fixReview(item.id, d),
      ),
      child: const Text('Fix'),
    ),
  ];
}
