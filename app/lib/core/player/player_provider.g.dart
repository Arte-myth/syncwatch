// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'player_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Provides the single [PlayerController] instance for the current room
/// session.  It is kept alive for the duration of the app since media_kit
/// re-use is preferred over re-creating the native player.
///
/// Marked [keepAlive] = true so it is not auto-disposed even when no widgets
/// are watching it; explicit disposal happens on room-leave (M2).

@ProviderFor(playerController)
final playerControllerProvider = PlayerControllerProvider._();

/// Provides the single [PlayerController] instance for the current room
/// session.  It is kept alive for the duration of the app since media_kit
/// re-use is preferred over re-creating the native player.
///
/// Marked [keepAlive] = true so it is not auto-disposed even when no widgets
/// are watching it; explicit disposal happens on room-leave (M2).

final class PlayerControllerProvider extends $FunctionalProvider<
    PlayerController,
    PlayerController,
    PlayerController> with $Provider<PlayerController> {
  /// Provides the single [PlayerController] instance for the current room
  /// session.  It is kept alive for the duration of the app since media_kit
  /// re-use is preferred over re-creating the native player.
  ///
  /// Marked [keepAlive] = true so it is not auto-disposed even when no widgets
  /// are watching it; explicit disposal happens on room-leave (M2).
  PlayerControllerProvider._()
      : super(
          from: null,
          argument: null,
          retry: null,
          name: r'playerControllerProvider',
          isAutoDispose: false,
          dependencies: null,
          $allTransitiveDependencies: null,
        );

  @override
  String debugGetCreateSourceHash() => _$playerControllerHash();

  @$internal
  @override
  $ProviderElement<PlayerController> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PlayerController create(Ref ref) {
    return playerController(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PlayerController value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PlayerController>(value),
    );
  }
}

String _$playerControllerHash() => r'bbaf3b5499611afd54edad1e436621cd94b8e129';
