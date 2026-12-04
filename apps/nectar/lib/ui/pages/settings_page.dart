import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../files.dart';
import '../format.dart';
import '../sync_panel.dart';
import '../../platform/voice.dart';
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
      padding: EdgeInsets.all(isNarrow(context) ? 16 : 24),
      children: [
        const PageHeader('Settings'),
        SyncPanel(state: state),
        const SizedBox(height: 16),
        Panel(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('This device'),
              row(
                'Lock when Nectar starts',
                'Asks for your fingerprint or phone PIN after a restart, not every time you open it.',
                Switch(
                  key: const Key('lockSwitch'),
                  value: state.lockEnabled,
                  onChanged: (v) => state.setPref('lock', v),
                ),
              ),
              if (voiceSupported)
                row(
                  'Voice language',
                  'Download it for offline use in Android settings (Google → Voice → Offline speech recognition) so your words stay on the phone.',
                  DropdownButton<String>(
                    value: state.voiceLocale,
                    items: [
                      for (final e in voiceLanguages.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => state.setPref('voiceLocale', v),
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
              const SectionTitle('Your data'),
              row(
                'Saved on this device',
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
          'Nectar M2 · Mac and Android with encrypted sync. Coming next: two-way Google Sheets (M3), nightly exports (M4).',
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
