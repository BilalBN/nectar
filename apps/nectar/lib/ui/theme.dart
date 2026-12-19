import 'package:material_ui/material_ui.dart';

/// Colours from the Nectar design (see the Phone & Mac UI canvas), in a
/// light and a dark version. [dark] is set by the app from the chosen
/// appearance; every colour below follows it.
abstract final class NColors {
  static bool dark = false;

  static Color _p(int light, int night) => Color(dark ? night : light);

  static Color get ground => _p(0xFFF6F6F3, 0xFF16181C);
  static Color get surface => _p(0xFFFFFFFF, 0xFF1F2227);
  static Color get sidebar => _p(0xFFEFEFEA, 0xFF1A1D21);
  static Color get ink => _p(0xFF15171C, 0xFFE8EAED);
  static Color get muted => _p(0xFF5B616E, 0xFF9AA1AD);
  static Color get border => _p(0xFFE4E4DF, 0xFF30343B);
  static Color get rule => _p(0xFFEFEFEA, 0xFF2A2E34);
  static Color get field => _p(0xFFF1F1ED, 0xFF262A30);

  /// Outline of fields and outlined buttons.
  static Color get fieldBorder => _p(0xFFD9D9D3, 0xFF3A3F46);

  /// Background of plain chips.
  static Color get chip => _p(0xFFEDEDE8, 0xFF2A2E34);
  static Color get accent => _p(0xFF0B7A63, 0xFF3DBF9C);
  static Color get accentDark => _p(0xFF075A49, 0xFF2FA484);
  static Color get accentTint => _p(0xFFE3F2EE, 0xFF173A31);

  /// Text and icons on the accent colour.
  static Color get onAccent => _p(0xFFFFFFFF, 0xFF0E1512);
  static Color get warn => _p(0xFF8A4B05, 0xFFE7B15C);
  static Color get warnTint => _p(0xFFFBF0DC, 0xFF3A2C14);
  static Color get warnBorder => _p(0xFFF0E1C2, 0xFF5A4520);

  /// The amber outline on a field to check.
  static Color get highlight => _p(0xFFE0B252, 0xFFE0B252);
  static Color get danger => _p(0xFFB42318, 0xFFF0776B);
  static Color get dangerTint => _p(0xFFFDECEA, 0xFF3D1F1C);
  static Color get info => _p(0xFF2448B5, 0xFF7FA0F5);
  static Color get infoTint => _p(0xFFEAF0FF, 0xFF1C2742);

  /// The business side's accent: deep blue, so you always know which side
  /// you're on. Personal stays green.
  static Color get biz => _p(0xFF1E3A8A, 0xFF7F9CF0);
  static Color get bizDark => _p(0xFF162B66, 0xFF6A88E0);
  static Color get bizTint => _p(0xFFE7ECF8, 0xFF1D2640);
  static Color get bizBorder => _p(0xFFC9D3EC, 0xFF33406A);
  static Color get bizSidebar => _p(0xFFECEEF3, 0xFF1A1E28);

  /// The (i) explanations.
  static Color get tooltipBg => _p(0xF0222831, 0xF0E8EAED);
  static Color get tooltipInk => _p(0xFFFFFFFF, 0xFF16181C);
}

/// A colour pair per company so entries are recognisable at a glance.
(Color fg, Color bg) entityColors(String? entity) {
  switch ((entity ?? 'Personal').trim().toLowerCase()) {
    case 'personal':
      return (NColors.info, NColors.infoTint);
    case 'cax':
      return NColors.dark
          ? (const Color(0xFFFFB27A), const Color(0xFF3A2618))
          : (const Color(0xFFA3420A), const Color(0xFFFDEEE4));
    case 'c4b':
    case 'gridnova':
      return NColors.dark
          ? (const Color(0xFFB79CF5), const Color(0xFF2B2140))
          : (const Color(0xFF6230C9), const Color(0xFFF0EAFD));
    case 'antcep':
      return NColors.dark
          ? (const Color(0xFF5ED1B3), const Color(0xFF163A31))
          : (const Color(0xFF0B6E5A), const Color(0xFFE0F2EC));
    default:
      return (NColors.muted, NColors.rule);
  }
}

/// The app's theme. On the business side the accent turns deep blue; the
/// switch between the two fades (MaterialApp animates theme changes).
ThemeData nectarTheme({bool business = false, bool dark = false}) {
  // The colours below read NColors in the asked-for mode.
  final was = NColors.dark;
  NColors.dark = dark;
  try {
    return _theme(business, dark);
  } finally {
    NColors.dark = was;
  }
}

ThemeData _theme(bool business, bool dark) {
  final accent = business ? NColors.biz : NColors.accent;
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: accent,
    onPrimary: NColors.onAccent,
    surface: NColors.surface,
    onSurface: NColors.ink,
    error: NColors.danger,
  );
  final base = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: NColors.ground,
    useMaterial3: true,
    visualDensity: VisualDensity.compact,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: NColors.ink,
      displayColor: NColors.ink,
    ),
    dividerColor: NColors.rule,
    dividerTheme: DividerThemeData(color: NColors.rule, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: NColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: NColors.fieldBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: NColors.fieldBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: accent, width: 1.5),
      ),
      labelStyle: TextStyle(color: NColors.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: NColors.onAccent,
        minimumSize: const Size(0, 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: NColors.ink,
        minimumSize: const Size(0, 40),
        side: BorderSide(color: NColors.fieldBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: NColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    // Dark only: in light mode Material's own look is the one designed.
    popupMenuTheme: dark ? PopupMenuThemeData(color: NColors.surface) : null,
    chipTheme: dark
        ? ChipThemeData(
            backgroundColor: NColors.chip,
            side: BorderSide(color: NColors.border),
          )
        : null,
    tooltipTheme: dark
        ? TooltipThemeData(
            decoration: BoxDecoration(
              color: NColors.tooltipBg,
              borderRadius: BorderRadius.circular(6),
            ),
            textStyle: TextStyle(color: NColors.tooltipInk, fontSize: 12),
          )
        : null,
  );
}
