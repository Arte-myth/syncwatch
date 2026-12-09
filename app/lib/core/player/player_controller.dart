import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'player_config.dart';

/// Wraps [media_kit]'s [Player] with SyncWatch-specific defaults and
/// a [programmaticChange] guard used by the sync engine to prevent
/// feedback loops when it applies remote state to the player.
///
/// One [PlayerController] lives for the lifetime of the room; it is created
/// by the [PlayerControllerProvider] in Riverpod and disposed when the
/// room is left.
class PlayerController {
  PlayerController() {
    _player = Player(
      configuration: const PlayerConfiguration(
        // libass must be enabled for ASS/SSA subtitle rendering.
        // On Android, PGS subtitles are detected but fail to render (known
        // libmpv limitation on mobile – documented in LICENSES.md).
        libass: true,
        // Buffering: internal demuxer cache.  Mode A's loopback proxy handles
        // actual buffering; this is for local/direct files.
        bufferSize: 32 * 1024 * 1024, // 32 MB
        logLevel: kDebugMode ? MPVLogLevel.warn : MPVLogLevel.error,
      ),
    );
    _videoController = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        hwdec: PlayerConfig.hwdecForPlatform(),
      ),
    );
    _applyMpvDefaults();
    _subscribeToEvents();
  }

  late final Player _player;
  late final VideoController _videoController;
  bool _disposed = false;

  // ── Programmatic change guard ──────────────────────────────────────────
  // When the sync engine applies remote state (seek/rate/play/pause) it sets
  // this flag so the resulting player events are tagged and ignored by the
  // sync engine's event listener.
  bool _programmaticChange = false;

  /// Wraps [action] so that any player events it triggers are tagged as
  /// programmatic and not echoed back as new sync commands.
  Future<void> applyRemoteState(Future<void> Function() action) async {
    _programmaticChange = true;
    try {
      await action();
    } finally {
      // Give mpv one event loop to flush the event before we clear the flag.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      _programmaticChange = false;
    }
  }

  /// Whether the last player event was triggered by [applyRemoteState].
  bool get isProgrammaticChange => _programmaticChange;

  // ── Exposed player & controller ───────────────────────────────────────
  Player get player => _player;
  VideoController get videoController => _videoController;

  // ── Convenience delegates ─────────────────────────────────────────────

  Stream<Duration> get positionStream => _player.stream.position;
  Stream<Duration> get durationStream => _player.stream.duration;
  Stream<bool> get playingStream => _player.stream.playing;
  Stream<bool> get bufferingStream => _player.stream.buffering;
  Stream<double> get rateStream => _player.stream.rate;
  Stream<Tracks> get tracksStream => _player.stream.tracks;
  Stream<Track> get trackStream => _player.stream.track;

  Duration get position => _player.state.position;
  Duration get duration => _player.state.duration;
  bool get playing => _player.state.playing;
  bool get buffering => _player.state.buffering;
  double get rate => _player.state.rate;
  Tracks get tracks => _player.state.tracks;
  Track get track => _player.state.track;

  // ── Playback controls ─────────────────────────────────────────────────

  Future<void> open(Media media) => _player.open(media);
  Future<void> play() => _player.play();
  Future<void> pause() => _player.pause();
  Future<void> seek(Duration position) => _player.seek(position);
  Future<void> setRate(double rate) => _player.setRate(rate);
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  Future<void> setAudioTrack(AudioTrack track) =>
      _player.setAudioTrack(track);

  Future<void> setSubtitleTrack(SubtitleTrack track) =>
      _player.setSubtitleTrack(track);

  Future<void> setVideoTrack(VideoTrack track) =>
      _player.setVideoTrack(track);

  // ── mpv property access (for HDR, hwdec overrides etc.) ───────────────

  Future<void> setProperty(String property, String value) async {
    final native = _player.platform;
    if (native is NativePlayer) {
      await native.setProperty(property, value);
    }
  }

  Future<String?> getProperty(String property) async {
    final native = _player.platform;
    if (native is NativePlayer) {
      return native.getProperty(property);
    }
    return null;
  }

  // ── Private helpers ───────────────────────────────────────────────────

  Future<void> _applyMpvDefaults() async {
    // Hardware decode – prefer platform-native backend, fall back to software.
    await setProperty('hwdec', PlayerConfig.hwdecForPlatform());
    // Tone-mapping for HDR→SDR displays.
    await setProperty('tone-mapping', PlayerConfig.toneMapping);
    // Demuxer cache for smooth local playback.
    await setProperty(
      'demuxer-readahead-secs',
      PlayerConfig.demuxerCacheSecs.toString(),
    );
    // Deband filter OFF by default (can be toggled in settings).
    await setProperty('deband', 'no');
  }

  StreamSubscription<bool>? _bufferingSub;

  void _subscribeToEvents() {
    // Additional event subscriptions will be wired by the sync engine in M3.
    // M0: just log buffering state changes in debug mode.
    _bufferingSub = _player.stream.buffering.listen((buffering) {
      if (kDebugMode) {
        // ignore: avoid_print
        print('[PlayerController] buffering=$buffering');
      }
    });
  }

  // ── Disposal ──────────────────────────────────────────────────────────

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _bufferingSub?.cancel();
    // VideoController registers its cleanup hook on player.platform.release,
    // so disposing the Player releases VideoController resources too.
    await _player.dispose();
  }
}
