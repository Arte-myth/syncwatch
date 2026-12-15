import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/player/player_config.dart';
import 'core/player/window_state_service.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ── media_kit MUST be initialised before any Player is created ──────────
  // Uses the LGPL libmpv/FFmpeg build from media_kit_libs_video.
  MediaKit.ensureInitialized();

  // Apply global mpv defaults and restore Windows bounds/min-size.
  PlayerConfig.applyGlobalDefaults();
  await WindowStateService.initialize();

  runApp(
    // Wrap the entire app in ProviderScope so all Riverpod providers are
    // scoped to the app lifetime.
    const ProviderScope(
      child: SyncWatchApp(),
    ),
  );
}

class SyncWatchApp extends ConsumerWidget {
  const SyncWatchApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    return ValueListenableBuilder<AppThemePreset>(
      valueListenable: AppTheme.themeNotifier,
      builder: (context, preset, _) {
        return MaterialApp.router(
          title: 'SyncWatch',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(preset),
          themeAnimationDuration: const Duration(milliseconds: 300),
          routerConfig: router,
        );
      },
    );
  }
}
