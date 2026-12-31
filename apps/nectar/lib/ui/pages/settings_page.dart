import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../platform/statement_passwords.dart';
import '../../platform/problem_log.dart';
import '../../platform/reminders.dart';
import '../../state/app_state.dart';
import '../companies_panel.dart';
import '../backup_dialogs.dart';
import '../files.dart';
import '../format.dart';
import '../reminders_panel.dart';
import '../sheets_panel.dart';
import '../sync_panel.dart';
import '../../platform/voice.dart';
import '../theme.dart';
import '../business/import_sheet.dart';
import 'home_page.dart';
import '../widgets.dart';
import '../attachments.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    Widget row(String title, String body, Widget action) => Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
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
                  style: TextStyle(fontSize: 12, color: NColors.muted),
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
          key: const Key('appearance'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle(
                'Appearance',
                info:
                    'Match follows this device: dark when your Mac or '
                    'phone turns dark, e.g. at night. Each device keeps its '
                    'own choice. Exported PDFs and Excel files stay white, '
                    'for printing.',
              ),
              SegmentedButton<String>(
                key: const Key('appearancePick'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: 'system',
                    icon: const Icon(Icons.brightness_auto_outlined, size: 18),
                    label: const Text('Match'),
                  ),
                  const ButtonSegment(
                    value: 'light',
                    icon: Icon(Icons.light_mode_outlined, size: 18),
                    label: Text('Light'),
                  ),
                  const ButtonSegment(
                    value: 'dark',
                    icon: Icon(Icons.dark_mode_outlined, size: 18),
                    label: Text('Dark'),
                  ),
                ],
                selected: {state.appearance},
                onSelectionChanged: (v) => state.setAppearance(v.first),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SheetsPanel(state: state),
        const SizedBox(height: 16),
        FilesSettings(state: state),
        const SizedBox(height: 16),
        if (Reminders.supported) ...[
          RemindersPanel(state: state),
          const SizedBox(height: 16),
        ],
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
                      style: TextStyle(fontSize: 12, color: NColors.muted),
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
              Expanded(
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
              if (state.lockEnabled)
                row(
                  'Fingerprint prompt',
                  'When you come back to a locked Nectar. It asks once at '
                      'most; leaving Nectar closes it.',
                  DropdownButton<String>(
                    key: const Key('unlockAsk'),
                    value: state.askOnOpen ? 'auto' : 'tap',
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(
                        value: 'auto',
                        child: Text('Ask straight away'),
                      ),
                      DropdownMenuItem(
                        value: 'tap',
                        child: Text('When I tap Unlock'),
                      ),
                    ],
                    onChanged: (v) => state.setPref('unlockAsk', v),
                  ),
                ),
              if (voiceSupported)
                row(
                  'Voice',
                  'Speech is turned into text on this device by Whisper, in English. When it stops listening on its own:',
                  DropdownButton<String>(
                    key: const Key('voiceStop'),
                    value: (state.pref('voiceStop') as String?) ?? '3',
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(
                        value: '3',
                        child: Text('After a 3 second pause'),
                      ),
                      DropdownMenuItem(
                        value: '5',
                        child: Text('After a 5 second pause'),
                      ),
                      DropdownMenuItem(
                        value: 'tap',
                        child: Text('Only when I tap Done'),
                      ),
                    ],
                    onChanged: (v) => state.setPref('voiceStop', v),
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
                'Back up everything',
                lastBackup(state) == null
                    ? 'One password-locked file with all your data. Keep it in '
                          'Google Drive; it works even if your server is gone.'
                    : 'Last backup: ${fullDate(lastBackup(state)!.toLocal())}. '
                          'One password-locked file with all your data.',
                FilledButton.tonal(
                  key: const Key('backupNow'),
                  onPressed: () => showBackupSave(context, state),
                  child: const Text('Back up'),
                ),
              ),
              if (Platform.isMacOS || state.files.keepsDrive)
                row(
                  'Daily backup to Google Drive',
                  !state.files.keepsDrive
                      ? 'Choose your Google Drive folder under Bills and files '
                            'first.'
                      : !state.autoBackupOn
                      ? 'Every day, a password-locked backup goes into '
                            'Nectar/Backups in your Drive folder. The last '
                            '${AppState.keepBackups} are kept.'
                      : [
                          state.lastAutoBackup == null
                              ? 'On. The first one is on its way.'
                              : 'On. Last: ${dayTime(state.lastAutoBackup!.toLocal())}.',
                          'In Nectar/Backups in Drive, the last '
                              '${AppState.keepBackups} kept. Restore below.',
                          ?state.autoBackupError,
                        ].join(' '),
                  state.autoBackupOn
                      ? OutlinedButton(
                          key: const Key('autoBackupOff'),
                          onPressed: state.stopAutoBackup,
                          child: const Text('Turn off'),
                        )
                      : FilledButton.tonal(
                          key: const Key('autoBackupOn'),
                          onPressed: state.files.keepsDrive
                              ? () => showAutoBackupSetup(context, state)
                              : null,
                          child: const Text('Turn on'),
                        ),
                ),
              row(
                'Statement passwords',
                'Passwords for locked card and bank statements, saved when '
                    'you tick "Remember". Kept only on this device, never '
                    'synced or backed up.',
                OutlinedButton(
                  key: const Key('statementPasswords'),
                  onPressed: () => showStatementPasswords(context, state),
                  child: const Text('See saved'),
                ),
              ),
              row(
                'Restore a backup',
                'Shows what\'s in the file first; nothing changes until you '
                    'confirm.',
                OutlinedButton(
                  key: const Key('restoreBackup'),
                  onPressed: () => showRestore(context, state),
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
        Panel(
          key: const Key('problemLog'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Icon(Icons.bug_report_outlined, color: NColors.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Problem log',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      ProblemLog.instance.lines.isEmpty
                          ? 'Nothing has gone wrong on this device.'
                          : '${ProblemLog.instance.lines.length} notes. Copy '
                                'and paste to Claude when something looks wrong.',
                      style: TextStyle(fontSize: 12, color: NColors.muted),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const Key('openProblemLog'),
                onPressed: () => showProblemLog(context, state),
                child: const Text('View'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          key: const Key('about'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Icon(Icons.info_outline, color: NColors.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Nectar ${state.appVersion}',
                      key: const Key('appVersion'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'This device: ${state.deviceName}. Tell Claude this '
                      'number when something looks wrong.',
                      style: TextStyle(fontSize: 12, color: NColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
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

Future<void> showProblemLog(BuildContext context, AppState state) {
  final log = ProblemLog.instance;
  final text = [
    'Nectar ${state.appVersion} · ${state.deviceName}',
    ...log.lines,
  ].join('\n');
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Problem log'),
      content: SizedBox(
        width: 560,
        height: 360,
        child: log.lines.isEmpty
            ? const Center(
                child: Text('Nothing has gone wrong on this device.'),
              )
            : SingleChildScrollView(
                child: SelectableText(
                  text,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
      ),
      actions: [
        if (log.lines.isNotEmpty)
          TextButton(
            onPressed: () async {
              await log.clear();
              if (c.mounted) Navigator.pop(c);
            },
            child: const Text('Clear'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          key: const Key('copyProblemLog'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: text));
            Navigator.pop(c);
            showMessage(context, 'Copied. Paste it to Claude.');
          },
          icon: const Icon(Icons.copy, size: 16),
          label: const Text('Copy'),
        ),
      ],
    ),
  );
}

/// The saved statement passwords, by account (never shown), to remove.
Future<void> showStatementPasswords(BuildContext context, AppState state) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('statementPasswordsBox'),
        title: const Text('Saved statement passwords'),
        content: SizedBox(width: 420, child: _SavedPasswords(state: state)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );

class _SavedPasswords extends StatefulWidget {
  const _SavedPasswords({required this.state});
  final AppState state;

  @override
  State<_SavedPasswords> createState() => _SavedPasswordsState();
}

class _SavedPasswordsState extends State<_SavedPasswords> {
  Map<String, String>? saved;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = await StatementPasswords.instance.all();
    if (mounted) setState(() => saved = m);
  }

  @override
  Widget build(BuildContext context) {
    final saved = this.saved;
    if (saved == null) return const LinearProgressIndicator();
    if (saved.isEmpty) {
      return const Text(
        'None yet. When a locked statement opens, tick "Remember for this '
        'card".',
      );
    }
    final names = {for (final a in widget.state.book!.accounts) a.id: a.name};
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final id in saved.keys)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.key_outlined),
            title: Text(names[id] ?? 'An account removed since'),
            trailing: TextButton(
              key: Key('forgetPassword-$id'),
              onPressed: () async {
                await StatementPasswords.instance.remove(id);
                await _load();
              },
              child: const Text('Forget'),
            ),
          ),
      ],
    );
  }
}
