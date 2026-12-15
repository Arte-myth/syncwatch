import 'package:material_ui/material_ui.dart';

/// Studio-dark accent presets. Strictly neutral obsidian surfaces with
/// non-blue, non-purple, non-pink warm & crisp accents.
enum AppThemePreset {
  amber(
    label: 'Studio Amber',
    primary: Color(0xFFF59E0B),
    onPrimary: Color(0xFF141004),
    secondary: Color(0xFF22C55E),
  ),
  scarlet(
    label: 'Theater Scarlet',
    primary: Color(0xFFE53935),
    onPrimary: Colors.white,
    secondary: Color(0xFFF59E0B),
  ),
  silver(
    label: 'Monochrome Silver',
    primary: Color(0xFFE4E4E7),
    onPrimary: Color(0xFF111113),
    secondary: Color(0xFFF59E0B),
  ),
  emerald(
    label: 'Studio Emerald',
    primary: Color(0xFF22C55E),
    onPrimary: Color(0xFF06160B),
    secondary: Color(0xFFF59E0B),
  );

  const AppThemePreset({
    required this.label,
    required this.primary,
    required this.onPrimary,
    required this.secondary,
  });

  final String label;
  final Color primary;
  final Color onPrimary;
  final Color secondary;
}

/// Neutral carbon/obsidian color tokens — zero blue or purple tint.
abstract final class SwColors {
  static const canvas = Color(0xFF0A0A0B);
  static const bar = Color(0xFF0E0E10);
  static const surface = Color(0xFF131316);
  static const surfaceElevated = Color(0xFF1A1A1E);
  static const surfaceHighest = Color(0xFF222227);
  static const inputFill = Color(0xFF161619);
  static const border = Color(0xFF26262B);
  static const borderStrong = Color(0xFF36363D);
  static const textPrimary = Color(0xFFF4F4F5);
  static const textSecondary = Color(0xFFA1A1AA);
  static const textMuted = Color(0xFF71717A);
  static const success = Color(0xFF22C55E);
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFEF4444);
}

/// SyncWatch application theme (neutral studio dark + user-selected accent).
abstract final class AppTheme {
  static final ValueNotifier<AppThemePreset> themeNotifier =
      ValueNotifier<AppThemePreset>(AppThemePreset.amber);

  static ThemeData dark([AppThemePreset? preset]) {
    final p = preset ?? themeNotifier.value;

    final colorScheme = ColorScheme.dark(
      primary: p.primary,
      onPrimary: p.onPrimary,
      primaryContainer: p.primary.withAlpha(36),
      onPrimaryContainer: p.primary,
      secondary: p.secondary,
      onSecondary: Colors.black,
      secondaryContainer: const Color(0xFF232329),
      onSecondaryContainer: SwColors.textPrimary,
      surface: SwColors.surface,
      onSurface: SwColors.textPrimary,
      onSurfaceVariant: SwColors.textSecondary,
      surfaceContainerLow: SwColors.surface,
      surfaceContainer: SwColors.surfaceElevated,
      surfaceContainerHigh: SwColors.surfaceHighest,
      surfaceContainerHighest: const Color(0xFF2A2A30),
      outline: SwColors.borderStrong,
      outlineVariant: SwColors.border,
      error: SwColors.danger,
      onError: Colors.white,
    );

    return ThemeData(
      colorScheme: colorScheme,
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: SwColors.canvas,
      canvasColor: SwColors.surface,
      dividerColor: SwColors.border,
      appBarTheme: const AppBarTheme(
        backgroundColor: SwColors.bar,
        foregroundColor: SwColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: SwColors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: SwColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: SwColors.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: SwColors.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: SwColors.borderStrong),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: SwColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: SwColors.borderStrong,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          side: BorderSide(color: SwColors.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: SwColors.surfaceHighest,
        contentTextStyle: const TextStyle(color: SwColors.textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: SwColors.borderStrong),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: SwColors.inputFill,
        labelStyle: const TextStyle(color: SwColors.textSecondary, fontSize: 13),
        hintStyle: const TextStyle(color: SwColors.textMuted, fontSize: 13),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: SwColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: SwColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: p.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.onPrimary,
          minimumSize: const Size(48, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: SwColors.textPrimary,
          minimumSize: const Size(48, 46),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          side: const BorderSide(color: SwColors.borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: SwColors.surfaceElevated,
        selectedColor: p.primary.withAlpha(36),
        side: const BorderSide(color: SwColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        labelStyle: const TextStyle(
          fontSize: 12.5,
          color: SwColors.textPrimary,
        ),
      ),
      sliderTheme: SliderThemeData(
        thumbColor: p.primary,
        activeTrackColor: p.primary,
        inactiveTrackColor: SwColors.surfaceHighest,
        overlayColor: p.primary.withAlpha(32),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
        trackHeight: 3.5,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.onPrimary;
          return SwColors.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.primary;
          return SwColors.surfaceHighest;
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return SwColors.surfaceHighest;
            }
            return SwColors.inputFill;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return p.primary;
            }
            return SwColors.textSecondary;
          }),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          side: WidgetStateProperty.all(const BorderSide(color: SwColors.border)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: SwColors.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: SwColors.borderStrong),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48), // Section 9: 48 dp touch targets
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        decoration: BoxDecoration(
          color: SwColors.surfaceHighest,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: SwColors.borderStrong),
        ),
        textStyle: const TextStyle(color: SwColors.textPrimary, fontSize: 12),
      ),
    );
  }
}
