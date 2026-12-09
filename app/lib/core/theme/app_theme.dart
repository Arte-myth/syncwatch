import 'package:material_ui/material_ui.dart';

/// SyncWatch application theme.
/// Dark-only in v1 as specified in the product requirements.
abstract final class AppTheme {
  static ThemeData dark() {
    const seedColor = Color(0xFF6C63FF); // Purple accent

    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
    );

    return ThemeData(
      colorScheme: colorScheme,
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xFF0D0D0D),
      appBarTheme: AppBarTheme(
        backgroundColor: const Color(0xFF0D0D0D),
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
      ),
      sliderTheme: SliderThemeData(
        thumbColor: colorScheme.primary,
        activeTrackColor: colorScheme.primary,
        inactiveTrackColor: colorScheme.surfaceContainerHighest,
        overlayShape: SliderComponentShape.noOverlay,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        trackHeight: 3,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48), // Section 9: 48 dp touch targets
        ),
      ),
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 500),
      ),
    );
  }
}
