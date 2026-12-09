import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'player_controller.dart';

part 'player_provider.g.dart';

/// Provides the single [PlayerController] instance for the current room
/// session.  It is kept alive for the duration of the app since media_kit
/// re-use is preferred over re-creating the native player.
///
/// Marked [keepAlive] = true so it is not auto-disposed even when no widgets
/// are watching it; explicit disposal happens on room-leave (M2).
@Riverpod(keepAlive: true)
PlayerController playerController(Ref ref) {
  final controller = PlayerController();
  ref.onDispose(controller.dispose);
  return controller;
}
