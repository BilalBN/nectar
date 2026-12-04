import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'files.dart';
import 'sync_panel.dart';
import 'theme.dart';
import 'widgets.dart';

/// First run: bring in the Personal Finance sheet, or start empty.
class Welcome extends StatefulWidget {
  const Welcome({super.key, required this.state});
  final AppState state;

  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  bool busy = false;
  String? error;

  Future<void> _import() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final bytes = await pickSheet();
      if (bytes != null) await widget.state.importSheet(bytes);
    } on FormatException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Couldn’t read that file: $e';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Panel(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Welcome to Nectar',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Start from your Personal Finance sheet. In Google Sheets choose File → Download → Microsoft Excel (.xlsx), then pick that file here. Your balances, cards, dues and recurring payments come across; anything that doesn’t add up waits in Needs review.',
                style: TextStyle(
                  fontSize: 14,
                  color: NColors.muted,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                key: const Key('importSheet'),
                onPressed: busy ? null : _import,
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Import Personal Finance (.xlsx)'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('joinFromMac'),
                onPressed: busy ? null : () => showJoin(context, widget.state),
                icon: const Icon(Icons.qr_code_scanner, size: 18),
                label: const Text('Join from my Mac'),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: busy ? null : widget.state.startEmpty,
                child: const Text('Start empty'),
              ),
              if (error != null) ...[
                const SizedBox(height: 16),
                Text(error!, style: const TextStyle(color: NColors.danger)),
              ],
              const SizedBox(height: 20),
              const Text(
                'Already using Nectar on your Mac? Choose Join from my Mac. Everything is encrypted on your devices before it syncs.',
                style: TextStyle(fontSize: 12, color: NColors.muted),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
