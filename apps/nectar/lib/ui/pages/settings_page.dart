import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../files.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    Widget row(String title, String body, Widget action) => Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: NColors.rule)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: const TextStyle(fontSize: 12, color: NColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          action,
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const PageHeader('Settings'),
        Panel(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Your data'),
              row(
                'Saved on this Mac',
                '${state.store.location}\nA dated copy is kept each day for 30 days.',
                OutlinedButton(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: state.store.location),
                    );
                    showMessage(context, 'Path copied');
                  },
                  child: const Text('Copy path'),
                ),
              ),
              row(
                'Back up now',
                'Saves everything to one file you choose, e.g. in Google Drive.',
                OutlinedButton(
                  onPressed: () async {
                    final path = await exportBackup(b, state.today);
                    if (path != null && context.mounted) {
                      showMessage(context, 'Saved to $path');
                    }
                  },
                  child: const Text('Export backup'),
                ),
              ),
              row(
                'Restore a backup',
                'Replaces what’s here with a backup file.',
                OutlinedButton(
                  onPressed: () => _restore(context),
                  child: const Text('Restore…'),
                ),
              ),
              row(
                'Start again from the sheet',
                'Replaces everything here with a fresh import of the Personal Finance workbook.',
                OutlinedButton(
                  onPressed: () => _reimport(context),
                  child: const Text('Re-import…'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Budget'),
              row(
                'Monthly personal limit',
                b.monthlyLimit == null
                    ? 'Not set'
                    : '${money(b.monthlyLimit!)} a month',
                OutlinedButton(
                  onPressed: () => _limit(context),
                  child: const Text('Change'),
                ),
              ),
              row(
                'Counting from',
                '${fullDate(b.startDate)} — opening balances are as of this date.',
                const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Nectar M1 · Mac. Coming next: Android app and widget (M2), encrypted sync and two-way Google Sheets (M3), nightly exports (M4).',
          style: TextStyle(fontSize: 12, color: NColors.muted),
        ),
      ],
    );
  }

  Future<bool> _confirm(
    BuildContext context,
    String title,
    String body,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _reimport(BuildContext context) async {
    if (!await _confirm(
      context,
      'Replace everything?',
      'Entries added in Nectar since the last import will be lost unless they are also in the sheet. Export a backup first if unsure.',
    )) {
      return;
    }
    final bytes = await pickSheet();
    if (bytes == null) return;
    try {
      final n = await state.importSheet(bytes);
      if (context.mounted) {
        showMessage(context, n == 0 ? 'Imported' : 'Imported · $n to review');
      }
    } on FormatException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  Future<void> _restore(BuildContext context) async {
    if (!await _confirm(
      context,
      'Restore a backup?',
      'Everything here is replaced by the backup.',
    )) {
      return;
    }
    try {
      final book = await pickBackup();
      if (book != null) await state.replaceBook(book);
    } on FormatException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  Future<void> _limit(BuildContext context) async {
    final c = TextEditingController(
      text: state.book!.monthlyLimit == null
          ? ''
          : amountInput(state.book!.monthlyLimit!),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Monthly personal limit'),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: c,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '₹ a month',
              helperText: 'Leave empty for none',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final v = evaluateArithmetic(c.text);
    await state.setMonthlyLimit(v == null ? null : rupeesToPaise(v));
  }
}
