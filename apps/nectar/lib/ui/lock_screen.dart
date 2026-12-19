import 'dart:async';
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
  Timer? _soon;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onResume: _maybeAsk,
      onInactive: _hold,
      onHide: _hold,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAsk());
  }

  /// Ask for the fingerprint by itself only once per lock, and only once
  /// Nectar has stayed in front for a moment: flicking past it in the app
  /// switcher doesn't ask. Locked with ⌘L, or set to wait: tap Unlock.
  void _maybeAsk() {
    final s = widget.state;
    if (!mounted || asking || s.autoAsked || s.lockedByHand || !s.askOnOpen) {
      return;
    }
    final now = WidgetsBinding.instance.lifecycleState;
    if (now != null && now != AppLifecycleState.resumed) return;
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 700), () {
      if (!mounted || s.autoAsked) return;
      s.autoAsked = true;
      _unlock();
    });
  }

  void _hold() => _soon?.cancel();

  @override
  void dispose() {
    _soon?.cancel();
    _life.dispose();
    super.dispose();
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
          if (!asking) ...[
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
