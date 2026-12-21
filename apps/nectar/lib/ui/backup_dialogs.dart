// Backing up everything to one password-sealed file, and restoring it.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'files.dart';
import 'format.dart';
import 'theme.dart';
import 'business/common.dart';
import 'widgets.dart';

/// When the last backup was saved, if ever.
DateTime? lastBackup(AppState s) {
  final v = s.pref('lastBackup') as String?;
  return v == null ? null : DateTime.tryParse(v);
}

String _when(DateTime t) {
  final l = t.toLocal();
  final m = l.minute.toString().padLeft(2, '0');
  return '${fullDate(l)}, ${l.hour}:$m';
}

/// Asks for a password, seals everything and saves the file.
Future<void> showBackupSave(BuildContext context, AppState s) async {
  final pass = TextEditingController();
  final again = TextEditingController();
  String? error;
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        Future<void> save() async {
          if (pass.text.length < 6) {
            set(() => error = 'Use at least 6 characters.');
            return;
          }
          if (pass.text != again.text) {
            set(() => error = 'The two passwords don\'t match.');
            return;
          }
          set(() {
            busy = true;
            error = null;
          });
          try {
            final now = DateTime.now();
            final bytes = await Backup.seal(
              s.book!,
              pass.text,
              now: now,
              device: s.deviceName,
            );
            final where = await saveBackup(bytes, Backup.fileName(now));
            if (where == null) {
              set(() => busy = false);
              return;
            }
            await s.setPref('lastBackup', now.toUtc().toIso8601String());
            if (c.mounted) Navigator.pop(c);
            if (context.mounted) showMessage(context, 'Backup saved');
          } catch (e) {
            set(() {
              busy = false;
              error = 'Could not save: $e';
            });
          }
        }

        return AlertDialog(
          title: const Text('Back up everything'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'One file with your ledger, business, settings and history, '
                  'locked with a password. Keep it in Google Drive or on your '
                  'Mac. It works without your server.',
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('backupPass'),
                  controller: pass,
                  obscureText: true,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('backupPass2'),
                  controller: again,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password again',
                  ),
                  onSubmitted: (_) => busy ? null : save(),
                ),
                const SizedBox(height: 10),
                Text(
                  'Keep the password somewhere safe. Without it the file '
                  'can\'t be opened, not even by Nectar.',
                  style: TextStyle(fontSize: 12, color: NColors.warn),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: TextStyle(color: NColors.danger)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('backupSave'),
              onPressed: busy ? null : save,
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save backup'),
            ),
          ],
        );
      },
    ),
  );
}

/// Turns on daily backups into Drive, with the password they open with.
Future<void> showAutoBackupSetup(BuildContext context, AppState s) async {
  final pass = TextEditingController();
  final again = TextEditingController();
  String? error;
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        Future<void> save() async {
          if (pass.text.length < 6) {
            set(() => error = 'Use at least 6 characters.');
            return;
          }
          if (pass.text != again.text) {
            set(() => error = 'The two passwords don\'t match.');
            return;
          }
          set(() {
            busy = true;
            error = null;
          });
          await s.setUpAutoBackup(pass.text);
          if (s.autoBackupError != null) {
            set(() {
              busy = false;
              error = s.autoBackupError;
            });
            return;
          }
          if (c.mounted) Navigator.pop(c);
          if (context.mounted) {
            showMessage(context, 'Daily backups on. Today\'s is saved.');
          }
        }

        return AlertDialog(
          key: const Key('autoBackupSetup'),
          title: const Text('Daily backup to Google Drive'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Every day this Mac saves a password-locked backup of '
                  'everything into Nectar/Backups in your Drive folder, and '
                  'keeps the last 30. Your bills are already in Drive.',
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('autoBackupPass'),
                  controller: pass,
                  obscureText: true,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('autoBackupPass2'),
                  controller: again,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password again',
                  ),
                  onSubmitted: (_) => busy ? null : save(),
                ),
                const SizedBox(height: 10),
                Text(
                  'You need this password to restore. Nectar keeps only a '
                  'key made from it on this Mac, never the password, so '
                  'note it somewhere safe.',
                  style: TextStyle(fontSize: 12, color: NColors.warn),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: TextStyle(color: NColors.danger)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('autoBackupSave'),
              onPressed: busy ? null : save,
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Turn on'),
            ),
          ],
        );
      },
    ),
  );
}

/// Picks a backup, opens it with its password, shows what's in it, and
/// replaces everything only when you say so.
Future<void> showRestore(BuildContext context, AppState s) async {
  final picked = await pickBackup();
  if (picked == null || !context.mounted) return;
  BackupContents? contents;
  try {
    if (picked.sealed) {
      contents = await _askPassword(context, picked);
      if (contents == null) return;
    } else {
      final b = picked.openPlain();
      contents = BackupContents(b, BackupInfo(created: DateTime.now()));
    }
  } on FormatException catch (e) {
    if (context.mounted) showMessage(context, e.message);
    return;
  }
  if (!context.mounted) return;
  final c = contents;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Restore this backup?'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (picked.sealed)
              KeyValue(
                'Saved',
                Text(
                  '${_when(c.info.created)}'
                  '${c.info.device == null ? '' : ' on ${c.info.device}'}',
                ),
              ),
            KeyValue('Entries', Text('${c.entries}')),
            if (c.lastEntry != null)
              KeyValue('Latest entry', Text(fullDate(c.lastEntry!))),
            KeyValue('Accounts', Text('${c.accounts}')),
            KeyValue('Projects', Text('${c.projects}')),
            const SizedBox(height: 12),
            Text(
              'Everything in Nectar now (${s.book!.txns.length} entries) is '
              'replaced by this backup, here and on your other devices once '
              'they sync.',
              style: TextStyle(color: NColors.warn),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('restoreConfirm'),
          style: FilledButton.styleFrom(backgroundColor: NColors.danger),
          onPressed: () => Navigator.pop(d, true),
          child: const Text('Replace everything'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await s.replaceBook(c.book);
  if (context.mounted) showMessage(context, 'Backup restored');
}

Future<BackupContents?> _askPassword(
  BuildContext context,
  PickedBackup picked,
) async {
  final pass = TextEditingController();
  String? error;
  var busy = false;
  return showDialog<BackupContents>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        Future<void> open() async {
          set(() {
            busy = true;
            error = null;
          });
          try {
            final got = await Backup.open(picked.bytes, pass.text);
            if (c.mounted) Navigator.pop(c, got);
          } on BackupPasswordError {
            set(() {
              busy = false;
              error = 'That password doesn\'t open this file.';
            });
          }
        }

        return AlertDialog(
          title: Text('Open ${picked.name}'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('restorePass'),
                  controller: pass,
                  obscureText: true,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Backup password',
                  ),
                  onSubmitted: (_) => busy ? null : open(),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: TextStyle(color: NColors.danger)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('restoreOpen'),
              onPressed: busy ? null : open,
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Open'),
            ),
          ],
        );
      },
    ),
  );
}
