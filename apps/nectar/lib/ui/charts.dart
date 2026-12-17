import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Colours for chart slices, in order. Distinct in light mode and readable
/// next to each other.
const sliceColors = [
  Color(0xFF0B7A63),
  Color(0xFF2448B5),
  Color(0xFFD9822B),
  Color(0xFF8E44AD),
  Color(0xFFC0392B),
  Color(0xFF16A085),
  Color(0xFFB7950B),
  Color(0xFF5D6D7E),
  Color(0xFFE84393),
];

Color sliceColor(int i) =>
    i < sliceColors.length ? sliceColors[i] : NColors.border;

/// Investments always get this, so they stand apart from spending.
Color get investColor =>
    NColors.dark ? const Color(0xFF9FB6FF) : const Color(0xFF3B4C9B);

/// A ring chart. [values] are drawn clockwise from the top; tapping a slice
/// calls [onTap] with its index.
class DonutChart extends StatelessWidget {
  const DonutChart({
    super.key,
    required this.values,
    this.size = 180,
    this.center,
    this.selected,
    this.onTap,
    this.colors,
  });

  final List<double> values;

  /// One per value; default: [sliceColor] by position.
  final List<Color>? colors;
  final double size;
  final Widget? center;
  final int? selected;
  final ValueChanged<int>? onTap;

  int? _hit(Offset p) {
    final c = Offset(size / 2, size / 2);
    final d = p - c;
    final r = d.distance;
    if (r < size * 0.28 || r > size / 2) return null;
    var a = math.atan2(d.dy, d.dx) + math.pi / 2;
    if (a < 0) a += 2 * math.pi;
    final total = values.fold<double>(0, (s, v) => s + v);
    if (total <= 0) return null;
    var acc = 0.0;
    for (var i = 0; i < values.length; i++) {
      acc += values[i] / total * 2 * math.pi;
      if (a <= acc) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: GestureDetector(
      onTapUp: onTap == null
          ? null
          : (e) {
              final i = _hit(e.localPosition);
              if (i != null) onTap!(i);
            },
      child: CustomPaint(
        painter: _DonutPainter(values, selected, colors),
        child: Center(child: center),
      ),
    ),
  );
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.values, this.selected, this.colors);
  final List<double> values;
  final List<Color>? colors;
  final int? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (s, v) => s + v);
    final stroke = size.width * 0.16;
    final rect = Rect.fromLTWH(
      stroke / 2 + 4,
      stroke / 2 + 4,
      size.width - stroke - 8,
      size.height - stroke - 8,
    );
    if (total <= 0) {
      canvas.drawArc(
        rect,
        0,
        2 * math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = NColors.rule,
      );
      return;
    }
    var start = -math.pi / 2;
    const gap = 0.012;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * 2 * math.pi;
      final on = selected == null || selected == i;
      canvas.drawArc(
        selected == i ? rect.inflate(3) : rect,
        start + (sweep > gap * 3 ? gap : 0),
        math.max(sweep - (sweep > gap * 3 ? gap * 2 : 0), 0.001),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = selected == i ? stroke + 4 : stroke
          ..color =
              (colors != null && i < colors!.length
                      ? colors![i]
                      : sliceColor(i))
                  .withValues(alpha: on ? 1 : 0.35),
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.values != values || old.selected != selected;
}

/// A thin horizontal bar for a share of a total.
class ShareBar extends StatelessWidget {
  const ShareBar({super.key, required this.fraction, required this.color});
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: SizedBox(
      height: 6,
      child: Stack(
        children: [
          Container(color: NColors.rule),
          FractionallySizedBox(
            widthFactor: fraction.clamp(0, 1),
            child: Container(color: color),
          ),
        ],
      ),
    ),
  );
}
