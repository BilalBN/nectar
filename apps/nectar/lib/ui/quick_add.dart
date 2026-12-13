import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import '../platform/voice.dart';
import 'entry_editor.dart';
import 'theme.dart';
import 'widgets.dart';

/// "Type a payment" box shown at the top of every page. Enter reads the
/// sentence and opens the confirm card.
class QuickAddBar extends StatefulWidget {
  const QuickAddBar({super.key, required this.state, required this.focusNode});
  final AppState state;
  final FocusNode focusNode;

  @override
  State<QuickAddBar> createState() => _QuickAddBarState();
}

class _QuickAddBarState extends State<QuickAddBar> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> speak() async {
    final heard = await listenForEntry(context, widget.state);
    if (heard == null || !mounted) return;
    controller.text = heard;
    await submit();
  }

  Future<void> submit() async {
    final text = controller.text.trim();
    final state = widget.state;
    final draft = text.isEmpty
        ? Draft(text: '', date: state.today)
        : state.quick.parse(text);
    final saved = await EntryEditor.show(
      context,
      state: state,
      draft: draft,
      heard: text,
      // Saving rebuilds the reader from the full history, so the next
      // sentence already learns from this one.
      onSave: state.saveDraft,
      attachNew: true,
    );
    if (!mounted) return;
    if (saved == true) {
      controller.clear();
      showMessage(context, 'Saved');
    }
    widget.focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: TextField(
      key: const Key('quickAdd'),
      controller: controller,
      focusNode: widget.focusNode,
      onSubmitted: (_) => submit(),
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        hintText: 'Quick add: "450 petrol on Octane"   ⌘K',
        hintStyle: const TextStyle(color: NColors.muted),
        prefixIcon: const Icon(Icons.add, color: NColors.accent, size: 20),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (voiceSupported)
              IconButton(
                key: const Key('macMic'),
                tooltip: 'Say it',
                icon: const Icon(Icons.mic_none, size: 18),
                onPressed: speak,
              ),
            IconButton(
              tooltip: 'Read and confirm',
              icon: const Icon(Icons.keyboard_return, size: 18),
              onPressed: submit,
            ),
          ],
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
      ),
    ),
  );
}
