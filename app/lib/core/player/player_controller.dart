import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'player_config.dart';
import 'player_ui_state.dart';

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

  // ── Convenience streams ───────────────────────────────────────────────

  Stream<Duration> get positionStream => _player.stream.position;
  Stream<Duration> get durationStream => _player.stream.duration;
  Stream<Duration> get bufferStream => _player.stream.buffer;
  Stream<bool> get playingStream => _player.stream.playing;
  Stream<bool> get bufferingStream => _player.stream.buffering;
  Stream<bool> get completedStream => _player.stream.completed;
  Stream<double> get rateStream => _player.stream.rate;
  Stream<double> get volumeStream => _player.stream.volume;
  Stream<PlaylistMode> get playlistModeStream => _player.stream.playlistMode;
  Stream<Tracks> get tracksStream => _player.stream.tracks;
  Stream<Track> get trackStream => _player.stream.track;
  Stream<String> get errorStream => _player.stream.error;

  // ── Convenience state getters ─────────────────────────────────────────

  Duration get position => _player.state.position;
  Duration get duration => _player.state.duration;
  Duration get buffer => _player.state.buffer;
  bool get playing => _player.state.playing;
  bool get buffering => _player.state.buffering;
  bool get completed => _player.state.completed;
  double get rate => _player.state.rate;
  double get volume => _player.state.volume;
  PlaylistMode get playlistMode => _player.state.playlistMode;
  Tracks get tracks => _player.state.tracks;
  Track get track => _player.state.track;
  int? get width => _player.state.width;
  int? get height => _player.state.height;

  // ── Playback controls ─────────────────────────────────────────────────

  Future<void> open(Media media, {bool play = true}) =>
      _player.open(media, play: play);

  Future<void> play() => _player.play();
  Future<void> pause() => _player.pause();
  Future<void> stop() => _player.stop();
  Future<void> playOrPause() => _player.playOrPause();
  Future<void> seek(Duration position) => _player.seek(position);
  Future<void> setRate(double rate) => _player.setRate(rate);
  Future<void> setVolume(double volume) =>
      _player.setVolume(volume.clamp(0.0, 200.0));
  Future<void> setPlaylistMode(PlaylistMode mode) =>
      _player.setPlaylistMode(mode);

  Future<void> setAudioTrack(AudioTrack track) =>
      _player.setAudioTrack(track);

  Future<void> setSubtitleTrack(SubtitleTrack track) =>
      _player.setSubtitleTrack(track);

  Future<void> setVideoTrack(VideoTrack track) =>
      _player.setVideoTrack(track);

  /// Loads an external subtitle file (`.srt`, `.ass`, `.ssa`, `.vtt`, `.sub`).
  Future<void> loadExternalSubtitle(
    String path, {
    String? title,
  }) {
    final track = SubtitleTrack.uri(
      path,
      title: title ?? path.split(RegExp(r'[/\\]')).last,
    );
    return _player.setSubtitleTrack(track);
  }

  /// Takes a PNG screenshot of the current video frame.
  Future<Uint8List?> screenshot({bool includeSubtitles = true}) =>
      _player.screenshot(
        format: 'image/png',
        includeLibassSubtitles: includeSubtitles,
      );

  // ── Subtitle styling & A/V delay (local only) ─────────────────────────

  Future<void> applySubtitleStyle(SubtitleStyleConfig style) async {
    await setProperty('sub-font-size', style.fontSize.round().toString());
    await setProperty('sub-color', style.textColorHex);
    await setProperty('sub-back-color', style.bgColorHex);
    await setProperty('sub-pos', style.verticalPos.clamp(0, 100).toString());
  }

  Future<void> setSubtitleDelay(double seconds) =>
      setProperty('sub-delay', seconds.toStringAsFixed(2));

  Future<void> setAudioDelay(double seconds) =>
      setProperty('audio-delay', seconds.toStringAsFixed(2));

  /// Reads current media telemetry (codecs, resolution, fps, bitrate, chapters).
  Future<MediaInfoSnapshot> getMediaInfo() async {
    final vcodec = await getProperty('video-codec') ?? '—';
    final acodec = await getProperty('audio-codec-name') ?? '—';
    final hwdec = await getProperty('hwdec-current') ?? 'no';
    final fpsRaw = await getProperty('estimated-vf-fps');
    final vBitrateRaw = await getProperty('video-bitrate');
    final chapterJson = await getProperty('chapter-list');

    final w = _player.state.width;
    final h = _player.state.height;
    final resolution = (w != null && h != null && w > 0 && h > 0)
        ? '$w×$h'
        : '—';

    final fpsParsed = double.tryParse(fpsRaw ?? '');
    final fps = fpsParsed != null && fpsParsed > 0
        ? '${fpsParsed.toStringAsFixed(2)} fps'
        : '—';

    final bitrateParsed = double.tryParse(vBitrateRaw ?? '');
    final bitrate = bitrateParsed != null && bitrateParsed > 0
        ? '${(bitrateParsed / 1000000).toStringAsFixed(2)} Mbps'
        : '—';

    final chapters = <ChapterEntry>[];
    if (chapterJson != null && chapterJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(chapterJson);
        if (decoded is List) {
          for (var i = 0; i < decoded.length; i++) {
            final item = decoded[i];
            if (item is Map<String, dynamic>) {
              final secs = (item['time'] as num?)?.toDouble() ?? 0.0;
              final title = (item['title'] as String?)?.trim();
              chapters.add(
                ChapterEntry(
                  index: i,
                  title: (title != null && title.isNotEmpty)
                      ? title
                      : 'Chapter ${i + 1}',
                  time: Duration(milliseconds: (secs * 1000).round()),
                ),
              );
            }
          }
        }
      } on FormatException {
        // Ignore malformed chapter JSON from exotic containers.
      }
    }

    return MediaInfoSnapshot(
      videoCodec: vcodec,
      audioCodec: acodec,
      resolution: resolution,
      fps: fps,
      bitrate: bitrate,
      hwdec: hwdec,
      chapters: chapters,
    );
  }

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
    // Allow volume boost up to 200 % locally (Section 9).
    await setProperty('volume-max', '200');
    // Automatic external subtitle encoding detection via uchardet (Section 9).
    await setProperty('sub-codepage', 'auto');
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
