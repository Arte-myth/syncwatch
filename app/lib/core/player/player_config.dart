import 'dart:io';

/// Global mpv configuration applied once at startup.
///
/// All properties here affect the *default* state of every [Player] created
/// via [media_kit]. Individual features (HDR, hwdec) can be overridden per
/// [PlayerController] after construction.
abstract final class PlayerConfig {
  /// Hardware-decode backend to request by default.
  /// We ask for 'auto-safe' which never causes a crash: mpv tries DXVA2/D3D11VA
  /// on Windows, MediaCodec on Android, and falls back to software if unavailable.
  static const String hwdecDefault = 'auto-safe';

  /// BT.2390 tone-map preserves highlight and shadow detail best for SDR displays.
  static const String toneMapping = 'bt.2390';

  /// How far ahead (in seconds) the internal mpv demuxer may read.
  /// This controls buffering for local files; network buffering for Mode A is
  /// handled by the loopback proxy (added in M6).
  static const double demuxerCacheSecs = 10.0;

  /// Drift thresholds used by [SyncDriftController] (copied here as the
  /// single source of truth; the controller imports from here).
  static const int driftIgnoreMs = 40;
  static const int driftRateNudgeMaxMs = 400;
  static const double driftRateNudgeFactor = 0.03; // 3 % speed adjustment
  static const int driftPollIntervalMs = 500;

  // ── Platform-specific defaults ─────────────────────────────────────────

  static void applyGlobalDefaults() {
    // media_kit does not expose a true "global property" API; properties must
    // be set per Player instance.  applyGlobalDefaults() is a hook called once
    // at startup for any future global-level setup (e.g., registering plugins).
    //
    // Per-player properties are applied in PlayerController._applyMpvDefaults().
  }

  /// Returns the platform-appropriate hwdec string.
  static String hwdecForPlatform() {
    if (Platform.isWindows) return 'd3d11va';   // prefer D3D11VA on Windows
    if (Platform.isAndroid) return 'mediacodec'; // prefer MediaCodec on Android
    return 'auto-safe';                          // safe fallback
  }
}
