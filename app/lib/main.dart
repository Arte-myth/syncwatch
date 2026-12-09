import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/player/player_config.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // ── media_kit MUST be initialised before any Player is created ──────────
  // Uses the LGPL libmpv/FFmpeg build from media_kit_libs_video.
  MediaKit.ensureInitialized();

  // Apply global mpv defaults from centralised config.
  PlayerConfig.applyGlobalDefaults();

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

    return MaterialApp.router(
      title: 'SyncWatch',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      routerConfig: router,
    );
  }
}
