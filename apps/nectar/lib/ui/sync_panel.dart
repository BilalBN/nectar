import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../state/app_state.dart';
import '../state/sync_api.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

const defaultServer = 'https://nectar.gridnovatech.in';

bool get canScan => Platform.isAndroid || Platform.isIOS;

/// Settings → Sync.
class SyncPanel extends StatelessWidget {
  const SyncPanel({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Sync between your devices'),
          if (!s.isSyncSetUp) ...[
            const Text(
              'Your Mac and phone keep their own full copy and swap changes through your server. Everything is encrypted on the device first; the server can’t read it.',
              style: TextStyle(fontSize: 13, color: NColors.muted, height: 1.4),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const Key('setUpSync'),
                  onPressed: () => showSetUpSync(context, state),
                  child: const Text('Set up sync (first device)'),
                ),
                OutlinedButton(
                  key: const Key('joinSync'),
                  onPressed: () => showJoin(context, state),
                  child: const Text('Join with a code'),
                ),
              ],
            ),
          ] else ...[
            SyncStatusLine(state: s),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: s.syncing ? null : s.syncNow,
                  icon: const Icon(Icons.sync, size: 18),
                  label: const Text('Sync now'),
                ),
                FilledButton.icon(
                  key: const Key('addDevice'),
                  onPressed: () => showJoinCode(context, state),
                  icon: const Icon(Icons.qr_code_2, size: 18),
                  label: const Text('Add a device'),
                ),
                OutlinedButton(
                  onPressed: () => showRecoveryKey(context, state),
                  child: const Text('Recovery key'),
                ),
                OutlinedButton(
                  onPressed: () => _devices(context),
                  child: const Text('Devices'),
                ),
                TextButton(
                  onPressed: () => _leave(context),
                  child: const Text('Turn off on this device'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Server: ${s.syncState!.serverUrl}',
              style: const TextStyle(fontSize: 12, color: NColors.muted),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _devices(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _DevicesDialog(state: state),
    );
  }

  Future<void> _leave(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Turn off sync on this device?'),
        content: const Text(
          'Your book stays here, but changes stop going to your other devices. You can join again with a code from another device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Turn off'),
          ),
        ],
      ),
    );
    if (ok == true) await state.leaveSync();
  }
}

/// "Synced 2 min ago", "3 changes waiting — offline", or the error.
class SyncStatusLine extends StatelessWidget {
  const SyncStatusLine({super.key, required this.state, this.compact = false});
  final AppState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final (Color color, String text) = switch (true) {
      _ when s.syncing => (NColors.accent, 'Syncing…'),
      _ when s.syncError != null && s.syncOffline => (
        NColors.warn,
        s.pendingChanges > 0
            ? 'Offline · ${s.pendingChanges} change${s.pendingChanges == 1 ? '' : 's'} waiting'
            : 'Offline · will retry',
      ),
      _ when s.syncError != null => (NColors.danger, s.syncError!),
      _ when s.lastSynced != null => (
        NColors.accent,
        'Synced ${_ago(s.lastSynced!, DateTime.now())}',
      ),
      _ => (NColors.muted, 'Not synced yet'),
    };
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: compact ? 1 : 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 12 : 13,
              color: compact ? NColors.muted : color,
            ),
          ),
        ),
      ],
    );
  }

  static String _ago(DateTime t, DateTime now) {
    final m = now.difference(t).inMinutes;
    if (m < 1) return 'just now';
    if (m < 60) return '$m min ago';
    final h = m ~/ 60;
    if (h < 24) return '$h h ago';
    return 'on ${shortDate(t)}';
  }
}

// ------------------------------------------------------------- dialogs

Future<void> showSetUpSync(BuildContext context, AppState state) async {
  final server = TextEditingController(text: defaultServer);
  final code = TextEditingController();
  final recovery = TextEditingController();
  var recovering = false;
  String? error;
  var busy = false;

  final done = await showDialog<bool>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (context, setLocal) => AlertDialog(
        title: const Text('Set up sync'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Do this once, on the device that has your book (your Mac). Get the setup code by running setup.sh on the droplet.',
                  style: TextStyle(
                    fontSize: 13,
                    color: NColors.muted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('server'),
                  controller: server,
                  decoration: const InputDecoration(labelText: 'Server'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('setupCode'),
                  controller: code,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Setup code',
                    hintText: 'XXXX-XXXX-XXXX-XXXX',
                  ),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: recovering,
                  onChanged: (v) => setLocal(() => recovering = v ?? false),
                  title: const Text(
                    'I lost all my devices and have my recovery key',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
                if (recovering) ...[
                  TextField(
                    controller: recovery,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Recovery key',
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'This device’s current book is replaced by the one on the server.',
                    style: TextStyle(fontSize: 12, color: NColors.warn),
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!, style: const TextStyle(color: NColors.danger)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('connect'),
            onPressed: busy
                ? null
                : () async {
                    setLocal(() {
                      busy = true;
                      error = null;
                    });
                    try {
                      await state.setUpSync(
                        server.text,
                        code.text,
                        recoveryKey: recovering ? recovery.text : null,
                      );
                      if (context.mounted) Navigator.pop(context, true);
                    } on SyncError catch (e) {
                      setLocal(() => error = e.message);
                    } on FormatException catch (e) {
                      setLocal(() => error = e.message);
                    }
                    setLocal(() => busy = false);
                  },
            child: Text(busy ? 'Connecting…' : 'Connect'),
          ),
        ],
      ),
    ),
  );
  if (done == true && context.mounted && !recovering) {
    await showRecoveryKey(context, state, firstTime: true);
  }
}

Future<void> showRecoveryKey(
  BuildContext context,
  AppState state, {
  bool firstTime = false,
}) => showDialog<void>(
  context: context,
  builder: (_) => AlertDialog(
    title: Text(firstTime ? 'Save your recovery key now' : 'Recovery key'),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'This key unlocks your synced data. If you lose every device, you need it (plus a new setup code from the droplet) to get your book back. Nobody else has it: not the server, not me. Keep it in your password manager.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 14),
          Panel(
            color: NColors.ground,
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              state.recoveryKey ?? '',
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () {
          Clipboard.setData(ClipboardData(text: state.recoveryKey ?? ''));
          showMessage(context, 'Recovery key copied');
        },
        child: const Text('Copy'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: Text(firstTime ? 'I’ve saved it' : 'Done'),
      ),
    ],
  ),
);

Future<void> showJoinCode(BuildContext context, AppState state) async {
  String? code;
  String? error;
  try {
    code = await state.makeJoinCode();
  } on SyncError catch (e) {
    error = e.message;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Add a device'),
      content: SizedBox(
        width: 380,
        child: error != null
            ? Text(error, style: const TextStyle(color: NColors.danger))
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'On your phone: open Nectar → Join from my Mac → Scan. Works once, for 15 minutes.',
                    style: TextStyle(fontSize: 13, height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(8),
                    child: QrImageView(
                      key: const Key('joinQr'),
                      data: code!,
                      size: 240,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Contains your encryption key. Only show it to your own devices.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: NColors.warn),
                  ),
                ],
              ),
      ),
      actions: [
        if (code != null)
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code!));
              showMessage(context, 'Join code copied');
            },
            child: const Text('Copy as text'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

Future<void> showJoin(BuildContext context, AppState state) async {
  final text = TextEditingController();
  String? error;
  var busy = false;
  final hasData = (state.book?.txns.isNotEmpty ?? false);

  await showDialog<bool>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (context, setLocal) {
        Future<void> join(String value) async {
          setLocal(() {
            busy = true;
            error = null;
          });
          try {
            await state.joinWithCode(value);
            if (context.mounted) Navigator.pop(context, true);
            return;
          } on SyncError catch (e) {
            error = e.message;
          } on FormatException catch (e) {
            error = e.message;
          }
          setLocal(() => busy = false);
        }

        return AlertDialog(
          title: const Text('Join from my Mac'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'On the Mac: Settings → Sync → Add a device. Then scan the QR code, or paste the code.',
                  style: TextStyle(fontSize: 13, height: 1.4),
                ),
                if (hasData) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'What’s on this device now is replaced by your synced book.',
                    style: TextStyle(fontSize: 12, color: NColors.warn),
                  ),
                ],
                const SizedBox(height: 14),
                if (canScan) ...[
                  FilledButton.icon(
                    key: const Key('scan'),
                    onPressed: busy
                        ? null
                        : () async {
                            final scanned = await Navigator.of(context)
                                .push<String>(
                                  MaterialPageRoute(
                                    builder: (_) => const ScanPage(),
                                  ),
                                );
                            if (scanned != null) await join(scanned);
                          },
                    icon: const Icon(Icons.qr_code_scanner, size: 18),
                    label: const Text('Scan the QR code'),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  key: const Key('joinCode'),
                  controller: text,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Or paste the join code',
                    hintText: 'nectar1:…',
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!, style: const TextStyle(color: NColors.danger)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('joinNow'),
              onPressed: busy ? null : () => join(text.text),
              child: Text(busy ? 'Joining…' : 'Join'),
            ),
          ],
        );
      },
    ),
  );
}

/// Full-screen camera that returns the first Nectar join code it sees.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan the code on your Mac')),
    body: MobileScanner(
      onDetect: (capture) {
        if (done) return;
        for (final b in capture.barcodes) {
          final v = b.rawValue;
          if (v != null && v.startsWith('nectar1:')) {
            done = true;
            Navigator.of(context).pop(v);
            return;
          }
        }
      },
    ),
  );
}

class _DevicesDialog extends StatefulWidget {
  const _DevicesDialog({required this.state});
  final AppState state;
  @override
  State<_DevicesDialog> createState() => _DevicesDialogState();
}

class _DevicesDialogState extends State<_DevicesDialog> {
  late Future<(List<Map<String, Object?>>, String)> list = widget.state
      .devices();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Your devices'),
    content: SizedBox(
      width: 420,
      child: FutureBuilder(
        future: list,
        builder: (context, snap) {
          if (snap.hasError) {
            return Text(
              '${snap.error}',
              style: const TextStyle(color: NColors.danger),
            );
          }
          if (!snap.hasData) {
            return const SizedBox(
              height: 80,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final (devices, me) = snap.data!;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final d in devices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${d['name']}${d['id'] == me ? ' (this one)' : ''}',
                  ),
                  subtitle: Text(
                    [
                      'Nectar ${widget.state.book?.devices[d['id']]?['version'] ?? 'older than 0.8.2'}',
                      if (d['last_seen'] != null)
                        'last seen ${shortDate(DateTime.fromMillisecondsSinceEpoch((d['last_seen'] as int) * 1000))}',
                    ].join(' · '),
                  ),
                  trailing: d['id'] == me
                      ? null
                      : TextButton(
                          onPressed: () async {
                            await widget.state.removeDevice(d['id'] as String);
                            setState(() => list = widget.state.devices());
                          },
                          child: const Text('Remove'),
                        ),
                ),
              const SizedBox(height: 8),
              const Text(
                'Removing a device stops it syncing. Its copy stays on it until you delete the app there.',
                style: TextStyle(fontSize: 12, color: NColors.muted),
              ),
            ],
          );
        },
      ),
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  );
}
