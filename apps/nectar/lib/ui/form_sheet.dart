import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'widgets.dart';

/// Keeps a full-screen form above the keyboard, so what you type and the
/// Save button stay in sight. (A full-screen dialog doesn't do this itself.)
class KeyboardSafe extends StatelessWidget {
  const KeyboardSafe({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedPadding(
    duration: const Duration(milliseconds: 120),
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(child: child),
  );
}

/// Opens [child] full screen on a phone and as a centred card on the Mac.
Future<T?> showFormSheet<T>(
  BuildContext context,
  Widget child, {
  double maxWidth = 520,
}) {
  final phone = isNarrow(context);
  return showDialog<T>(
    context: context,
    builder: (_) => phone
        ? Dialog.fullscreen(child: KeyboardSafe(child: child))
        : Dialog(
            insetPadding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: 760),
              child: child,
            ),
          ),
  );
}

/// Title, scrolling fields and the buttons at the bottom.
class FormSheet extends StatelessWidget {
  const FormSheet({
    super.key,
    required this.title,
    required this.fields,
    required this.actions,
    this.subtitle,
    this.onSubmit,
  });

  final String title;
  final String? subtitle;
  final List<Widget> fields;
  final List<Widget> actions;

  /// What Enter does (usually Save). Null: Enter does nothing special.
  final FutureOr<void> Function()? onSubmit;

  @override
  Widget build(BuildContext context) {
    final body = _body(context);
    if (onSubmit == null) return body;
    return EnterSubmits(onSubmit: onSubmit!, child: body);
  }

  Widget _body(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: NColors.muted,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
      Flexible(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
          children: fields,
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: NColors.rule)),
        ),
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: actions,
        ),
      ),
    ],
  );
}

/// A labelled text field.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.number = false,
    this.help,
    this.fieldKey,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool number;
  final String? help;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : TextInputType.text,
      inputFormatters: number
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]'))]
          : null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: help,
        helperMaxLines: 3,
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

/// A labelled drop-down.
class LabeledPicker<T> extends StatelessWidget {
  const LabeledPicker({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final e in items.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
      onChanged: (v) {
        if (v != null || null is T) onChanged(v as T);
      },
    ),
  );
}

/// Enter (or ⌘Enter) runs [onSubmit] once: pressing it again while it's
/// still saving does nothing, so nothing is saved twice.
class EnterSubmits extends StatefulWidget {
  const EnterSubmits({super.key, required this.onSubmit, required this.child});
  final FutureOr<void> Function() onSubmit;
  final Widget child;

  @override
  State<EnterSubmits> createState() => _EnterSubmitsState();
}

class _EnterSubmitsState extends State<EnterSubmits> {
  bool busy = false;
  final node = FocusNode(debugLabel: 'EnterSubmits');

  @override
  void initState() {
    super.initState();
    // If no field took the cursor, hold the keys here so Enter works
    // straight away. (Never takes focus from a field that has it.)
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => WidgetsBinding.instance.addPostFrameCallback((_) {
        final f = FocusManager.instance.primaryFocus;
        if (mounted && (f == null || f is FocusScopeNode)) {
          node.requestFocus();
        }
      }),
    );
  }

  @override
  void dispose() {
    node.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    busy = true;
    try {
      await widget.onSubmit();
    } finally {
      busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.enter): submit,
      const SingleActivator(LogicalKeyboardKey.numpadEnter): submit,
      const SingleActivator(LogicalKeyboardKey.enter, meta: true): submit,
    },
    child: Focus(focusNode: node, child: widget.child),
  );
}
