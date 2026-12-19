import 'package:material_ui/material_ui.dart';

/// Alaap's visual language: quiet, warm, and low-stimulation.
///
/// Light mode uses a warm off-white paper with deep slate ink, muted sage/teal
/// accents, and warm amber highlights. Dark mode shifts to a midnight indigo
/// slate with softened sage-teal and amber so evening sessions stay calm.
abstract final class AlaapColors {
  // Light
  static const lightBg = Color(0xFFF6F4EF);
  static const lightSurface = Color(0xFFFFFDF9);
  static const lightSurfaceAlt = Color(0xFFEDF1EC);
  static const lightInk = Color(0xFF1F2D30);
  static const lightMuted = Color(0xFF6C7F7C);
  static const lightOutline = Color(0xFFDCD6CA);
  static const lightTeal = Color(0xFF2E6E65);
  static const lightSage = Color(0xFF7C9A8E);
  static const lightAmber = Color(0xFFD2924A);
  static const lightAmberSoft = Color(0xFFF7EAD7);

  // Dark
  static const darkBg = Color(0xFF0F1620);
  static const darkSurface = Color(0xFF172230);
  static const darkSurfaceAlt = Color(0xFF1E2C3C);
  static const darkInk = Color(0xFFE8EEF0);
  static const darkMuted = Color(0xFF9BAEB4);
  static const darkOutline = Color(0xFF33475C);
  static const darkTeal = Color(0xFF82C9BA);
  static const darkSage = Color(0xFF9DB8AC);
  static const darkAmber = Color(0xFFE9B46D);
  static const darkAmberSoft = Color(0xFF3A2F21);

  static const danger = Color(0xFFB4543C);
  static const dangerDark = Color(0xFFF0A38D);
}

ThemeData buildLightTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AlaapColors.lightTeal,
    brightness: Brightness.light,
  ).copyWith(
    primary: AlaapColors.lightTeal,
    onPrimary: Colors.white,
    secondary: AlaapColors.lightSage,
    onSecondary: Colors.white,
    tertiary: AlaapColors.lightAmber,
    onTertiary: const Color(0xFF2B1D0B),
    surface: AlaapColors.lightSurface,
    onSurface: AlaapColors.lightInk,
    onSurfaceVariant: AlaapColors.lightMuted,
    outline: AlaapColors.lightOutline,
    outlineVariant: AlaapColors.lightOutline,
    surfaceContainerLowest: AlaapColors.lightSurface,
    surfaceContainerLow: AlaapColors.lightSurface,
    surfaceContainer: AlaapColors.lightSurfaceAlt,
    surfaceContainerHigh: AlaapColors.lightSurfaceAlt,
    surfaceContainerHighest: AlaapColors.lightSurfaceAlt,
    error: AlaapColors.danger,
  );
  return _baseTheme(scheme, AlaapColors.lightBg, AlaapColors.lightInk, AlaapColors.lightMuted);
}

ThemeData buildDarkTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AlaapColors.darkTeal,
    brightness: Brightness.dark,
  ).copyWith(
    primary: AlaapColors.darkTeal,
    onPrimary: const Color(0xFF0B2420),
    secondary: AlaapColors.darkSage,
    onSecondary: const Color(0xFF10201C),
    tertiary: AlaapColors.darkAmber,
    onTertiary: const Color(0xFF2B1D0B),
    surface: AlaapColors.darkSurface,
    onSurface: AlaapColors.darkInk,
    onSurfaceVariant: AlaapColors.darkMuted,
    outline: AlaapColors.darkOutline,
    outlineVariant: AlaapColors.darkOutline,
    surfaceContainerLowest: AlaapColors.darkBg,
    surfaceContainerLow: AlaapColors.darkSurface,
    surfaceContainer: AlaapColors.darkSurfaceAlt,
    surfaceContainerHigh: AlaapColors.darkSurfaceAlt,
    surfaceContainerHighest: AlaapColors.darkSurfaceAlt,
    error: AlaapColors.dangerDark,
  );
  return _baseTheme(scheme, AlaapColors.darkBg, AlaapColors.darkInk, AlaapColors.darkMuted);
}

ThemeData _baseTheme(ColorScheme scheme, Color bg, Color ink, Color muted) {
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final text = base.textTheme.apply(bodyColor: ink, displayColor: ink).copyWith(
    headlineMedium: base.textTheme.headlineMedium?.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: -0.4,
      height: 1.2,
    ),
    headlineSmall: base.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      height: 1.25,
    ),
    titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
    titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.5),
    bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.45),
    bodySmall: base.textTheme.bodySmall?.copyWith(color: muted, height: 1.4),
    labelLarge: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.1),
  );
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: scheme.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(color: scheme.outline),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide(color: scheme.outlineVariant),
      labelStyle: text.bodySmall?.copyWith(color: ink, fontWeight: FontWeight.w500),
      selectedColor: scheme.primary.withValues(alpha: 0.16),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primary.withValues(alpha: 0.16),
      elevation: 0,
      height: 68,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelSmall?.copyWith(
          color: states.contains(WidgetState.selected) ? scheme.primary : muted,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? scheme.primary : muted,
        ),
      ),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.outlineVariant,
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: 0.12),
      trackHeight: 6,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
  );
}
