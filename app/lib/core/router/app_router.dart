import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../features/player/presentation/spike_player_screen.dart';

part 'app_router.g.dart';

/// Top-level application router.
/// Routes added per milestone; M0 exposes only the spike player.
@riverpod
GoRouter appRouter(Ref ref) {
  return GoRouter(
    initialLocation: '/player-spike',
    routes: [
      GoRoute(
        path: '/player-spike',
        builder: (context, state) => const SpikePlayerScreen(),
      ),
      // M2: /home, /create-room, /join/:code
      // M3+: /room/:code
    ],
  );
}
