import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../files.dart';
import '../form_sheet.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';

/// Picks the Business Project Tracker, checks it, and imports on approval.
Future<void> importBusinessSheet(BuildContext context, AppState state) async {
  final bytes = await pickSheet();
  if (bytes == null || !context.mounted) return;
  BusinessSheetImport imp;
  try {
    imp = BusinessSheetImport.fromXlsx(bytes);
  } on FormatException catch (e) {
    if (context.mounted) {
      showMessage(context, 'That isn\'t the tracker: ${e.message}');
    }
    return;
  }
  if (!context.mounted) return;
  await showBusinessImport(context, state, imp);
}

Future<void> showBusinessImport(
  BuildContext context,
  AppState state,
  BusinessSheetImport imp,
) => showFormSheet(context, BusinessImportSheet(state, imp), maxWidth: 680);

class BusinessImportSheet extends StatefulWidget {
  const BusinessImportSheet(this.state, this.imp, {super.key});
  final AppState state;
  final BusinessSheetImport imp;
  @override
  State<BusinessImportSheet> createState() => _BusinessImportSheetState();
}

class _BusinessImportSheetState extends State<BusinessImportSheet> {
  late final checks = widget.imp.check();
  late final Map<String, String?> ledgerFor = () {
    final s = widget.state;
    final probe = NectarBook(
      startDate: s.book!.startDate,
      accounts: s.book!.accounts,
      business: widget.imp.book,
    );
    return <String, String?>{...suggestAccountLinks(probe)};
  }();
  bool showAll = false;
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final b = widget.imp.book;
    final bad = checks.where((c) => !c.matches).toList();
    final replacing = !s.book!.business.isEmpty;
    return FormSheet(
      title: 'Import the Business Project Tracker',
      subtitle:
          '${b.projects.length} projects · ${b.lines.length} cost lines · '
          '${b.receipts.length} receipts · ${b.payments.length} vendor '
          'payments · ${b.expenses.length} expenses',
      fields: [
        Panel(
          color: bad.isEmpty ? NColors.accentTint : NColors.warnTint,
          borderColor: bad.isEmpty ? NColors.accentTint : NColors.warnBorder,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    bad.isEmpty ? Icons.check_circle : Icons.error_outline,
                    color: bad.isEmpty ? NColors.accent : NColors.warn,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      key: const Key('importVerdict'),
                      bad.isEmpty
                          ? 'All ${checks.length} figures match the sheet.'
                          : '${bad.length} of ${checks.length} figures differ '
                                'from the sheet.',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              muted(
                checks.isEmpty
                    ? 'The file has no saved results to compare (save it in '
                          'Excel or Sheets once and try again).'
                    : 'Totals, every project, line, vendor, account, payment '
                          'and receipt, worked out by Nectar and compared '
                          'with what the sheet shows.',
              ),
              for (final c in bad)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${c.label}: sheet ${c.show(c.sheet)}, '
                    'Nectar ${c.show(c.nectar)}',
                  ),
                ),
              TextButton(
                onPressed: () => setState(() => showAll = !showAll),
                child: Text(showAll ? 'Hide the list' : 'Show every figure'),
              ),
              if (showAll)
                for (final c in checks)
                  KeyValue(
                    c.label,
                    Text(
                      c.show(c.nectar),
                      style: TextStyle(
                        color: c.matches ? null : NColors.danger,
                      ),
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (widget.imp.notes.isNotEmpty) ...[
          const SectionTitle('Worth a look'),
          for (final n in widget.imp.notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• $n', style: const TextStyle(fontSize: 13)),
            ),
          const SizedBox(height: 12),
        ],
        const SectionTitle('Which of these are in your personal ledger?'),
        muted(
          'Business money through your own accounts then shows in your '
          'personal balances too. You approve each link in Ledger links.',
        ),
        const SizedBox(height: 8),
        for (final a in b.accounts.where(
          (a) => a.ownership != Ownership.company,
        ))
          LabeledPicker<String?>(
            label: a.name,
            value: ledgerFor[a.id],
            items: {
              null: 'Not in my ledger',
              for (final x in s.book!.accounts.where((x) => !x.archived))
                x.id: x.name,
            },
            onChanged: (v) => setState(() => ledgerFor[a.id] = v),
          ),
        if (replacing)
          Panel(
            color: NColors.warnTint,
            borderColor: NColors.warnBorder,
            child: const Text(
              'This replaces the business records you have now, on every '
              'device. Your personal ledger is not touched.',
            ),
          ),
      ],
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('confirmBizImport'),
          onPressed: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  await s.applyBusinessImport(widget.imp, ledgerFor);
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: Text(replacing ? 'Replace and import' : 'Import'),
        ),
      ],
    );
  }
}
