import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../features/player/presentation/syncwatch_player_screen.dart';
import '../../features/room/presentation/home_screen.dart';
import '../../features/room/presentation/room_screen.dart';

part 'app_router.g.dart';

/// Top-level application router supporting home/create/join, deep links
/// (`syncwatch://join/CODE`), room view, and standalone local player.
@riverpod
GoRouter appRouter(Ref ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/join/:code',
        builder: (context, state) => HomeScreen(
          initialJoinCode: state.pathParameters['code'],
        ),
      ),
      GoRoute(
        path: '/room/:code',
        builder: (context, state) {
          final code = state.pathParameters['code'] ?? '';
          final extra = state.extra;
          final map = extra is Map<String, dynamic>
              ? extra
              : const <String, dynamic>{};
          return RoomScreen(
            roomCode: code,
            initialPassword: map['password'] as String?,
            serverUrl: map['serverUrl'] as String?,
          );
        },
      ),
      GoRoute(
        path: '/player-spike',
        builder: (context, state) => const SyncWatchPlayerScreen(),
      ),
    ],
  );
}
