import 'dart:async';
import 'dart:math';

/// Bandwidth assessment & pacing helpers for Mode A peer-assisted hosting.
class BandwidthAssessment {
  const BandwidthAssessment({
    required this.videoBitrateMbps,
    required this.requiredUploadMbps,
    required this.measuredUploadMbps,
    required this.viewerCount,
    required this.sufficient,
    this.warningMessage,
  });

  final double videoBitrateMbps;
  final double requiredUploadMbps;
  final double measuredUploadMbps;
  final int viewerCount;
  final bool sufficient;
  final String? warningMessage;
}

class BandwidthProbe {
  BandwidthProbe._();

  /// Estimates media bitrate in bits per second from [fileSizeBytes] and
  /// [durationMs]. Falls back to 5 Mbps when duration is unknown.
  static int estimateBitrateBps({
    required int fileSizeBytes,
    required int durationMs,
  }) {
    if (fileSizeBytes <= 0 || durationMs <= 0) {
      return 5 * 1000 * 1000;
    }
    final secs = max(1.0, durationMs / 1000.0);
    return ((fileSizeBytes * 8) / secs).round();
  }

  /// Estimates required host upload Mbps accounting for peer-assisted relay:
  /// - 0 viewers -> 0
  /// - 1 viewer  -> 1.0x bitrate
  /// - >=2 viewers with peer relay -> ~1.15x bitrate (host sends ~1 copy plus retries)
  static double estimateRequiredUploadMbps({
    required int videoBitrateBps,
    required int viewerCount,
    bool peerRelayEnabled = true,
  }) {
    if (viewerCount <= 0) return 0.0;
    final videoMbps = videoBitrateBps / 1000000.0;
    if (viewerCount == 1) return videoMbps;
    final multiplier = peerRelayEnabled ? 1.15 : viewerCount.toDouble();
    return videoMbps * multiplier;
  }

  static BandwidthAssessment evaluate({
    required int fileSizeBytes,
    required int durationMs,
    required int viewerCount,
    required double measuredUploadMbps,
    bool peerRelayEnabled = true,
  }) {
    final bps = estimateBitrateBps(
      fileSizeBytes: fileSizeBytes,
      durationMs: durationMs,
    );
    final videoMbps = bps / 1000000.0;
    final requiredMbps = estimateRequiredUploadMbps(
      videoBitrateBps: bps,
      viewerCount: viewerCount,
      peerRelayEnabled: peerRelayEnabled,
    );

    final sufficient =
        viewerCount <= 0 || measuredUploadMbps >= requiredMbps * 1.1;
    final warning = sufficient
        ? null
        : 'Host upload (${measuredUploadMbps.toStringAsFixed(1)} Mbps) may be '
            'insufficient for ${requiredMbps.toStringAsFixed(1)} Mbps '
            'estimated stream demand.';

    return BandwidthAssessment(
      videoBitrateMbps: videoMbps,
      requiredUploadMbps: requiredMbps,
      measuredUploadMbps: measuredUploadMbps,
      viewerCount: viewerCount,
      sufficient: sufficient,
      warningMessage: warning,
    );
  }
}

/// Simple token-bucket upload rate limiter used when host caps upload speed.
class UploadRateLimiter {
  UploadRateLimiter({this.maxBytesPerSecond});

  int? maxBytesPerSecond;
  DateTime _windowStart = DateTime.now();
  int _sentInWindow = 0;

  Future<void> throttle(int bytesToSend) async {
    final cap = maxBytesPerSecond;
    if (cap == null || cap <= 0) return;

    final now = DateTime.now();
    final elapsedMs = now.difference(_windowStart).inMilliseconds;
    if (elapsedMs >= 1000) {
      _windowStart = now;
      _sentInWindow = 0;
    }

    _sentInWindow += bytesToSend;
    if (_sentInWindow > cap) {
      final remainingMs = (1000 - elapsedMs).clamp(10, 1000);
      await Future<void>.delayed(Duration(milliseconds: remainingMs));
      _windowStart = DateTime.now();
      _sentInWindow = 0;
    }
  }
}
