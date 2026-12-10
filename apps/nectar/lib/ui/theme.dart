import 'package:material_ui/material_ui.dart';

/// Colours from the Nectar design (see the Phone & Mac UI canvas).
abstract final class NColors {
  static const ground = Color(0xFFF6F6F3);
  static const surface = Color(0xFFFFFFFF);
  static const sidebar = Color(0xFFEFEFEA);
  static const ink = Color(0xFF15171C);
  static const muted = Color(0xFF5B616E);
  static const border = Color(0xFFE4E4DF);
  static const rule = Color(0xFFEFEFEA);
  static const field = Color(0xFFF1F1ED);
  static const accent = Color(0xFF0B7A63);
  static const accentDark = Color(0xFF075A49);
  static const accentTint = Color(0xFFE3F2EE);
  static const warn = Color(0xFF8A4B05);
  static const warnTint = Color(0xFFFBF0DC);
  static const warnBorder = Color(0xFFF0E1C2);
  static const danger = Color(0xFFB42318);
  static const info = Color(0xFF2448B5);
  static const infoTint = Color(0xFFEAF0FF);

  /// The business side's accent: deep blue, so you always know which side
  /// you're on. Personal stays green.
  static const biz = Color(0xFF1E3A8A);
  static const bizDark = Color(0xFF162B66);
  static const bizTint = Color(0xFFE7ECF8);
}

/// A colour pair per company so entries are recognisable at a glance.
(Color fg, Color bg) entityColors(String? entity) {
  switch ((entity ?? 'Personal').trim().toLowerCase()) {
    case 'personal':
      return (NColors.info, NColors.infoTint);
    case 'cax':
      return (const Color(0xFFA3420A), const Color(0xFFFDEEE4));
    case 'c4b':
    case 'gridnova':
      return (const Color(0xFF6230C9), const Color(0xFFF0EAFD));
    case 'antcep':
      return (const Color(0xFF0B6E5A), const Color(0xFFE0F2EC));
    default:
      return (NColors.muted, NColors.rule);
  }
}

/// The app's theme. On the business side the accent turns deep blue; the
/// switch between the two fades (MaterialApp animates theme changes).
ThemeData nectarTheme({bool business = false}) {
  final accent = business ? NColors.biz : NColors.accent;
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    primary: accent,
    surface: NColors.surface,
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
    dividerTheme: const DividerThemeData(color: NColors.rule, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: NColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFD9D9D3)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFD9D9D3)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: accent, width: 1.5),
      ),
      labelStyle: const TextStyle(color: NColors.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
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
        side: const BorderSide(color: Color(0xFFD9D9D3)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: NColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
