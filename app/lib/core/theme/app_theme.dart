import 'package:material_ui/material_ui.dart';

/// Cinematic color presets users can switch live from Settings.
enum AppThemePreset {
  violet(
    label: 'Midnight Violet',
    primary: Color(0xFF7C6BFF),
    secondary: Color(0xFF2CE5B5),
    glow: Color(0x447C6BFF),
  ),
  crimson(
    label: 'Cinema Crimson',
    primary: Color(0xFFFF4D6D),
    secondary: Color(0xFFFFB347),
    glow: Color(0x44FF4D6D),
  ),
  cyan(
    label: 'Nordic Cyan',
    primary: Color(0xFF00D2FF),
    secondary: Color(0xFF818CF8),
    glow: Color(0x4400D2FF),
  ),
  emerald(
    label: 'Emerald Aurora',
    primary: Color(0xFF2CE5B5),
    secondary: Color(0xFF38BDF8),
    glow: Color(0x442CE5B5),
  );

  const AppThemePreset({
    required this.label,
    required this.primary,
    required this.secondary,
    required this.glow,
  });

  final String label;
  final Color primary;
  final Color secondary;
  final Color glow;
}

/// Core dark surface tokens shared across SyncWatch screens.
abstract final class SwColors {
  static const canvas = Color(0xFF08090E);
  static const surface = Color(0xFF10121B);
  static const surfaceElevated = Color(0xFF161926);
  static const surfaceGlass = Color(0xCC151824);
  static const inputFill = Color(0xFF131622);
  static const border = Color(0x1CFFFFFF);
  static const borderStrong = Color(0x33FFFFFF);
  static const textPrimary = Color(0xFFF4F6FB);
  static const textSecondary = Color(0xFFA2A9BE);
  static const textMuted = Color(0xFF6B728A);
  static const success = Color(0xFF2CE5B5);
  static const warning = Color(0xFFFFB347);
  static const danger = Color(0xFFFF5A6E);
}

/// SyncWatch application theme.
/// Dark-only in v1 with switchable accent presets.
abstract final class AppTheme {
  static final ValueNotifier<AppThemePreset> themeNotifier =
      ValueNotifier<AppThemePreset>(AppThemePreset.violet);

  static ThemeData dark([AppThemePreset? preset]) {
    final p = preset ?? themeNotifier.value;

    final baseScheme = ColorScheme.fromSeed(
      seedColor: p.primary,
      brightness: Brightness.dark,
    );

    final colorScheme = baseScheme.copyWith(
      primary: p.primary,
      secondary: p.secondary,
      surface: SwColors.surface,
      surfaceContainerLow: SwColors.surface,
      surfaceContainer: SwColors.surfaceElevated,
      surfaceContainerHigh: const Color(0xFF1D2133),
      surfaceContainerHighest: const Color(0xFF24293E),
      outline: SwColors.borderStrong,
      outlineVariant: SwColors.border,
      error: SwColors.danger,
    );

    return ThemeData(
      colorScheme: colorScheme,
      useMaterial3: true,
      scaffoldBackgroundColor: SwColors.canvas,
      canvasColor: SwColors.surface,
      dividerColor: SwColors.border,
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0B0D14),
        foregroundColor: SwColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: SwColors.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: SwColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: SwColors.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: SwColors.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: SwColors.borderStrong),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: SwColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: Color(0x44FFFFFF),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          side: BorderSide(color: SwColors.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: SwColors.surfaceElevated,
        contentTextStyle: const TextStyle(color: SwColors.textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: SwColors.borderStrong),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: SwColors.inputFill,
        labelStyle: const TextStyle(color: SwColors.textSecondary, fontSize: 13),
        hintStyle: const TextStyle(color: SwColors.textMuted, fontSize: 13),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: SwColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: SwColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            letterSpacing: 0.1,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: SwColors.surfaceElevated,
        selectedColor: p.primary.withAlpha(48),
        side: const BorderSide(color: SwColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: const TextStyle(fontSize: 12.5),
      ),
      sliderTheme: SliderThemeData(
        thumbColor: p.primary,
        activeTrackColor: p.primary,
        inactiveTrackColor: const Color(0xFF252A3D),
        overlayColor: p.primary.withAlpha(40),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        trackHeight: 4,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return SwColors.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.primary;
          return const Color(0xFF252A3D);
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          side: WidgetStateProperty.all(const BorderSide(color: SwColors.border)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: SwColors.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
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
          color: const Color(0xF01C2030),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: SwColors.borderStrong),
        ),
        textStyle: const TextStyle(color: SwColors.textPrimary, fontSize: 12),
      ),
    );
  }
}
