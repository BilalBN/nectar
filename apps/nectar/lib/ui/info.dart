// Small things that keep screens light: an (i) to tap for the explanation
// instead of a paragraph, and amounts that count up when they change.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import 'format.dart';
import 'theme.dart';

/// An (i): hover on the Mac shows the explanation; a click or tap opens it
/// in a small box, the same on the Mac and the phone.
class InfoDot extends StatelessWidget {
  const InfoDot(this.text, {super.key, this.size = 15, this.title});
  final String text;
  final double size;

  /// Heading for the box (e.g. the section name).
  final String? title;

  Future<void> _open(BuildContext context) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('infoBox'),
      title: title == null ? null : Text(title!),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Text(text, style: const TextStyle(fontSize: 14, height: 1.4)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Got it'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Tooltip(
    message: text,
    triggerMode: TooltipTriggerMode.longPress,
    showDuration: const Duration(seconds: 8),
    waitDuration: const Duration(milliseconds: 250),
    preferBelow: true,
    constraints: const BoxConstraints(maxWidth: 320),
    padding: const EdgeInsets.all(10),
    textStyle: TextStyle(fontSize: 13, color: NColors.tooltipInk, height: 1.35),
    decoration: BoxDecoration(
      color: NColors.tooltipBg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: InkResponse(
      onTap: () => _open(context),
      radius: size + 4,
      child: Padding(
        // A bigger spot to hit than the icon itself.
        padding: const EdgeInsets.all(4),
        child: Icon(Icons.info_outline, size: size, color: NColors.muted),
      ),
    ),
  );
}

/// An amount that counts up to its value, and glides when it changes.
class CountUp extends StatefulWidget {
  const CountUp(this.value, {super.key, this.style, this.exact = false});
  final Paise value;
  final TextStyle? style;
  final bool exact;

  @override
  State<CountUp> createState() => _CountUpState();
}

class _CountUpState extends State<CountUp> {
  late double from = widget.value * 0.6;

  @override
  void didUpdateWidget(CountUp old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) from = old.value.toDouble();
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: from, end: widget.value.toDouble()),
    duration: const Duration(milliseconds: 750),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => Text(
      widget.exact ? moneyExact(v.round()) : money(v.round()),
      style: widget.style,
    ),
  );
}

/// A bar that grows to its share when it appears.
class GrowBar extends StatelessWidget {
  const GrowBar({
    super.key,
    required this.share,
    required this.color,
    this.height = 8,
    this.background,
  });
  final double share;
  final Color color;
  final double height;
  final Color? background;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height / 2),
    child: Container(
      height: height,
      color: background ?? NColors.rule,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: share.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: v,
          child: Container(color: color),
        ),
      ),
    ),
  );
}

/// One bar split into parts that grow in from the left, with a legend.
/// Tap a part's (i) for what it means.
class SplitBar extends StatelessWidget {
  const SplitBar({super.key, required this.parts, this.height = 16});
  final List<({String label, Paise value, Color color, String? info})> parts;
  final double height;

  @override
  Widget build(BuildContext context) {
    final shown = parts.where((p) => p.value > 0).toList();
    final total = shown.fold<Paise>(0, (a, p) => a + p.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(height / 2),
          child: Container(
            height: height,
            color: NColors.rule,
            alignment: Alignment.centerLeft,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, t, child) =>
                  FractionallySizedBox(widthFactor: t, child: child),
              child: Row(
                children: [
                  for (final p in shown)
                    Expanded(
                      flex: total == 0
                          ? 1
                          : (p.value * 1000 ~/ total).clamp(1, 1000),
                      child: Container(color: p.color),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            for (final p in parts)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: p.color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    p.label,
                    style: TextStyle(fontSize: 12, color: NColors.muted),
                  ),
                  const SizedBox(width: 6),
                  CountUp(
                    p.value,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (p.info != null) ...[
                    const SizedBox(width: 4),
                    InfoDot(p.info!, size: 13),
                  ],
                ],
              ),
          ],
        ),
      ],
    );
  }
}
