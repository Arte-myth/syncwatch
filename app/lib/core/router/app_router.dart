import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../features/player/presentation/syncwatch_player_screen.dart';

part 'app_router.g.dart';

/// Top-level application router.
/// Routes added per milestone; M1 exposes the full player screen.
@riverpod
GoRouter appRouter(Ref ref) {
  return GoRouter(
    initialLocation: '/player-spike',
    routes: [
      GoRoute(
        path: '/player-spike',
        builder: (context, state) => const SyncWatchPlayerScreen(),
      ),
      // M2: /home, /create-room, /join/:code
      // M3+: /room/:code
    ],
  );
}
