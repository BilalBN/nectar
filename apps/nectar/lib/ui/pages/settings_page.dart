import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../companies_panel.dart';
import '../files.dart';
import '../format.dart';
import '../sync_panel.dart';
import '../../platform/voice.dart';
import '../theme.dart';
import '../business/import_sheet.dart';
import 'home_page.dart';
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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Business',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      state.book!.business.isEmpty
                          ? 'Bring in your Business Project Tracker (.xlsx). Nectar checks every figure before saving.'
                          : '${state.book!.business.projects.length} projects. Importing the tracker again replaces them.',
                      style: const TextStyle(
                        fontSize: 12,
                        color: NColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                key: const Key('settingsBizImport'),
                onPressed: () => importBusinessSheet(context, state),
                child: const Text('Import tracker'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Home', style: TextStyle(fontWeight: FontWeight.w600)),
                    SizedBox(height: 2),
                    Text(
                      'Choose which numbers and panels Home shows, and their order.',
                      style: TextStyle(fontSize: 12, color: NColors.muted),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                key: const Key('settingsHome'),
                onPressed: () => showHomeLayoutEditor(context, state),
                child: const Text('Customise'),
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
              const SectionTitle('This device'),
              row(
                'Lock Nectar',
                'Asks for your fingerprint, Touch ID or device PIN. While locked, '
                    'and in the app switcher, your numbers are hidden.',
                Switch(
                  key: const Key('lockSwitch'),
                  value: state.lockEnabled,
                  onChanged: (v) => state.setPref('lock', v),
                ),
              ),
              if (state.lockEnabled)
                row(
                  'Lock again after',
                  'Time away from Nectar before it asks again.',
                  DropdownButton<int>(
                    key: const Key('lockAfter'),
                    value: state.lockAfterMinutes,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('Right away')),
                      DropdownMenuItem(value: 1, child: Text('1 minute')),
                      DropdownMenuItem(value: 5, child: Text('5 minutes')),
                      DropdownMenuItem(value: 15, child: Text('15 minutes')),
                      DropdownMenuItem(value: 60, child: Text('1 hour')),
                      DropdownMenuItem(value: -1, child: Text('Only at start')),
                    ],
                    onChanged: (v) => state.setPref('lockAfter', v),
                  ),
                ),
              if (voiceSupported)
                row(
                  'Voice',
                  'Speech is turned into text on this device by Whisper, in English. Your names (accounts, people, companies) help it spell them right.',
                  const Icon(Icons.mic_none, color: NColors.accent),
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
                '${fullDate(b.startDate)}. Opening balances are as of this date.',
                const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        CompaniesPanel(state: state),
        const SizedBox(height: 16),
        const Text(
          'Nectar 0.3 · Mac and Android with encrypted sync, claims and statement checks. Coming next: business ledger (M3).',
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
