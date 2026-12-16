import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/device.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// Shown after a restart (or Lock now) until fingerprint or PIN.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.state});
  final AppState state;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  bool asking = false;

  @override
  void initState() {
    super.initState();
    // Opening the app, or coming back after it locked itself: you're here
    // to get in, so ask right away. Locked with ⌘L: wait for Unlock.
    if (!widget.state.lockedByHand) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
    }
  }

  Future<void> _unlock() async {
    if (asking) return;
    setState(() => asking = true);
    // No screen lock on the device: nothing to check against.
    widget.state.authenticating = true;
    final bool ok;
    try {
      ok = !await AppLock.available() || await AppLock.unlock();
    } finally {
      widget.state.authenticating = false;
      widget.state.authEnded = widget.state.clock();
    }
    if (!mounted) return;
    setState(() => asking = false);
    if (ok) widget.state.unlock();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline, size: 40, color: NColors.accent),
          const SizedBox(height: 16),
          const Text(
            'Nectar is locked',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 20),
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.enter): _unlock,
              const SingleActivator(LogicalKeyboardKey.space): _unlock,
            },
            child: Focus(
              autofocus: true,
              child: FilledButton(
                key: const Key('unlock'),
                onPressed: asking ? null : _unlock,
                child: const Text('Unlock'),
              ),
            ),
          ),
          if (widget.state.lockedByHand) ...[
            const SizedBox(height: 8),
            Text(
              Platform.isAndroid || Platform.isIOS
                  ? 'Tap Unlock'
                  : 'Press Enter or click Unlock',
              style: TextStyle(fontSize: 12, color: NColors.muted),
            ),
          ],
        ],
      ),
    ),
  );
}
