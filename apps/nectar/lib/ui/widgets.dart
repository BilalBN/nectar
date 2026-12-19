import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import 'info.dart';
import 'theme.dart';

/// Below this width the phone layout is used.
const phoneWidth = 720.0;
bool isNarrow(BuildContext context) =>
    MediaQuery.sizeOf(context).width < phoneWidth;

/// White rounded panel used for every group on a page.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsets padding;

  /// Null: the usual surface and border for the current appearance.
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color ?? NColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: borderColor ?? NColors.border),
    ),
    // Rows inside can show taps (ink) on the panel itself.
    child: Material(type: MaterialType.transparency, child: child),
  );
}

/// Label above a big number. Always the same height, with or without a
/// footnote, so a page doesn't jump about as numbers come and go.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.footnote,
    this.warn = false,
    this.onTap,
    this.action,
    this.amount,
    this.info,
  });

  final String label;
  final String value;

  /// When set, the value counts up to this amount.
  final Paise? amount;

  /// Tap the (i) next to the label for this.
  final String? info;
  final Widget? footnote;
  final bool warn;
  final VoidCallback? onTap;

  /// A small button in the top corner (e.g. export a PDF).
  final Widget? action;

  static const height = 98.0;

  TextStyle get _valueStyle => TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w700,
    color: warn ? NColors.warn : NColors.ink,
  );

  @override
  Widget build(BuildContext context) {
    final tile = Panel(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
      color: warn ? NColors.warnTint : NColors.surface,
      borderColor: warn ? NColors.warnBorder : NColors.border,
      child: SizedBox(
        height: height - 22,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: warn ? NColors.warn : NColors.muted,
                    ),
                  ),
                ),
                if (info != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: InfoDot(info!, size: 14),
                  ),
                if (action != null)
                  SizedBox(height: 18, child: action)
                else if (onTap != null)
                  Icon(Icons.chevron_right, size: 16, color: NColors.muted),
              ],
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: amount == null
                  ? Text(value, maxLines: 1, style: _valueStyle)
                  : CountUp(amount!, style: _valueStyle),
            ),
            const Spacer(),
            DefaultTextStyle.merge(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: NColors.muted),
              child: footnote ?? const Text(' '),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return tile;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: tile),
    );
  }
}

/// Small coloured label: an entity, a status, a count.
class Chip2 extends StatelessWidget {
  const Chip2(
    this.text, {
    super.key,
    required Color this.fg,
    required Color this.bg,
  }) : _tone = null;

  /// A company's name in its colours (blank: Personal).
  const Chip2.entity(String? entity, {super.key})
    : text = entity,
      _tone = _Tone.entity,
      fg = null,
      bg = null;

  const Chip2.good(this.text, {super.key})
    : _tone = _Tone.good,
      fg = null,
      bg = null;

  const Chip2.warn(this.text, {super.key})
    : _tone = _Tone.warn,
      fg = null,
      bg = null;

  const Chip2.quiet(this.text, {super.key})
    : _tone = _Tone.quiet,
      fg = null,
      bg = null;

  const Chip2.info(this.text, {super.key})
    : _tone = _Tone.info,
      fg = null,
      bg = null;

  final _Tone? _tone;

  final String? text;
  final Color? fg;
  final Color? bg;

  (Color, Color) get _colors => switch (_tone) {
    _Tone.good => (NColors.accent, NColors.accentTint),
    _Tone.warn => (NColors.warn, NColors.warnTint),
    _Tone.quiet => (NColors.muted, NColors.rule),
    _Tone.info => (NColors.info, NColors.infoTint),
    _Tone.entity => entityColors(text),
    null => (fg!, bg!),
  };

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: _colors.$2,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      (text == null || text!.trim().isEmpty)
          ? (_tone == _Tone.entity ? 'Personal' : '')
          : text!,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        color: _colors.$1,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}

enum _Tone { good, warn, quiet, info, entity }

/// Page heading with optional actions on the right.
class PageHeader extends StatelessWidget {
  const PageHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.actions = const [],
    this.info,
  });

  final String title;
  final String? subtitle;

  /// Tap the (i) next to the title for this.
  final String? info;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      runSpacing: 8,
      spacing: 12,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text.rich(
              TextSpan(
                text: title,
                children: [
                  if (info != null)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: InfoDot(info!, size: 17),
                      ),
                    ),
                ],
              ),
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  subtitle!,
                  style: TextStyle(fontSize: 13, color: NColors.muted),
                ),
              ),
          ],
        ),
        if (actions.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 8, children: actions),
      ],
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing, this.info});
  final String text;
  final Widget? trailing;

  /// Tap the (i) for the explanation, instead of a paragraph under it.
  final String? info;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  text,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (info != null) ...[
                const SizedBox(width: 2),
                InfoDot(info!, title: text),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Text(text, style: TextStyle(color: NColors.muted, fontSize: 13)),
  );
}

/// Progress bar for spend against a limit.
class LimitBar extends StatelessWidget {
  const LimitBar({super.key, required this.fraction});
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final over = fraction > 1;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: fraction.clamp(0, 1).toDouble(),
        minHeight: 8,
        backgroundColor: NColors.chip,
        color: over ? NColors.danger : NColors.accent,
      ),
    );
  }
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
