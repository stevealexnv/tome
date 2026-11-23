import 'package:material_ui/material_ui.dart';

/// Tome's dark palette, tuned to sit next to the Dota 2 client.
class TomeColors {
  static const background = Color(0xFF0D1117);
  static const surface = Color(0xFF161B22);
  static const surfaceHigh = Color(0xFF1F2630);
  static const border = Color(0xFF2B3440);
  static const text = Color(0xFFE6EDF3);
  static const textMuted = Color(0xFF8B96A5);
  static const accent = Color(0xFFD8452E); // Dota red
  static const gold = Color(0xFFE8B84A);
  static const mana = Color(0xFF4FA3E8);

  static const strength = Color(0xFFE5533D);
  static const agility = Color(0xFF52C25B);
  static const intelligence = Color(0xFF3FA8E3);
  static const universal = Color(0xFFB98AE6);

  static Color attribute(String attr) => switch (attr) {
        'str' => strength,
        'agi' => agility,
        'int' => intelligence,
        _ => universal,
      };

  static Color itemQuality(String? q) => switch (q) {
        'epic' => const Color(0xFFA55BE0),
        'artifact' => const Color(0xFFE8833A),
        'rare' => const Color(0xFF4E8DE6),
        'secret_shop' => const Color(0xFF4FC1B5),
        'consumable' => const Color(0xFF8BC34A),
        _ => textMuted,
      };
}

/// [translucent] is set when the window has a Mica backdrop: the page
/// background becomes a tint of [TomeColors.background] at
/// [backgroundOpacity] (0 = pure Mica, 1 = solid), so Mica shows through
/// while the palette keeps its blue-black look. Cards and fields stay
/// opaque for contrast. The user sets it in Settings → Window.
ThemeData buildTomeTheme({bool translucent = false, double backgroundOpacity = 0.55}) {
  final pageColor = translucent
      ? TomeColors.background.withValues(alpha: backgroundOpacity.clamp(0.0, 1.0))
      : TomeColors.background;

  final scheme = ColorScheme.fromSeed(
    seedColor: TomeColors.accent,
    brightness: Brightness.dark,
  ).copyWith(
    primary: TomeColors.accent,
    surface: TomeColors.surface,
    onSurface: TomeColors.text,
  );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: pageColor,
    // Transparent over a translucent page, or the tint would stack up.
    appBarTheme: AppBarTheme(
      backgroundColor: translucent ? Colors.transparent : TomeColors.background,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    // Dark snackbars to match the app (the default is a light one).
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: TomeColors.surfaceHigh,
      contentTextStyle: TextStyle(color: TomeColors.text, fontSize: 13.5),
      behavior: SnackBarBehavior.floating,
    ),
    dividerColor: TomeColors.border,
    textTheme: const TextTheme(
      headlineSmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: TomeColors.text),
      titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: TomeColors.text),
      bodyMedium: TextStyle(fontSize: 13.5, height: 1.45, color: TomeColors.text),
      bodySmall: TextStyle(fontSize: 12, color: TomeColors.textMuted),
      labelSmall: TextStyle(fontSize: 11, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: TomeColors.textMuted),
    ),
  );
}
