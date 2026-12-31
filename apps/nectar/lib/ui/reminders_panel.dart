// Settings → Payment reminders (phone and Mac).

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../platform/reminders.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

class RemindersPanel extends StatefulWidget {
  const RemindersPanel({super.key, required this.state});
  final AppState state;

  @override
  State<RemindersPanel> createState() => _RemindersPanelState();
}

class _RemindersPanelState extends State<RemindersPanel> {
  bool? allowed;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final a = await Reminders.instance.allowed();
    if (mounted) setState(() => allowed = a);
  }

  Future<void> _allow() async {
    await Reminders.instance.askPermission();
    await Reminders.instance.refresh(widget.state);
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final on = s.remindersOn;
    final next = on && s.book != null
        ? paymentReminders(s.book!, s.clock())
        : const <PaymentReminder>[];
    return Panel(
      key: const Key('remindersPanel'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const Key('reminders'),
            contentPadding: EdgeInsets.zero,
            value: on,
            onChanged: (v) async {
              await s.setPref('reminders', v);
              if (v) await Reminders.instance.askPermission();
              await Reminders.instance.refresh(s);
              await _check();
            },
            title: const Text(
              'Payment reminders',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'A notification at 9 am the day before and on the day of each '
              'regular payment and card bill. Paid ones stop reminding.',
            ),
          ),
          if (on && allowed == false)
            Row(
              children: [
                Expanded(
                  child: Text(
                    Platform.isMacOS
                        ? 'Notifications are turned off for Nectar. Turn them '
                              'on in System Settings → Notifications → Nectar.'
                        : 'Notifications are turned off for Nectar on this '
                              'phone.',
                    style: TextStyle(fontSize: 12, color: NColors.warn),
                  ),
                ),
                TextButton(
                  key: const Key('allowReminders'),
                  onPressed: _allow,
                  child: const Text('Allow'),
                ),
              ],
            ),
          if (on && next.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Next: ${next.first.title} · ${next.length} set',
                style: TextStyle(fontSize: 12, color: NColors.muted),
              ),
            ),
        ],
      ),
    );
  }
}
