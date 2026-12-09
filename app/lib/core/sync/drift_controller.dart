import 'package:flutter/foundation.dart';

import '../player/player_config.dart';

enum DriftActionType {
  none,
  restoreRate,
  nudgeRate,
  hardSeek,
}

@immutable
class DriftDecision {
  const DriftDecision({
    required this.type,
    required this.driftMs,
    this.targetRate,
    this.targetPositionMs,
  });

  final DriftActionType type;

  /// `actualPositionMs - targetPositionMs` (positive = ahead, negative = behind).
  final int driftMs;
  final double? targetRate;
  final int? targetPositionMs;
}

/// Pure drift correction controller implementing Section 7 thresholds:
/// - `|drift| < 40 ms` -> ignore (restore [baseRate] if currently nudged)
/// - `40 ms <= |drift| < 400 ms` -> nudge playback rate by ±3 %
/// - `|drift| >= 400 ms` -> hard seek
class DriftController {
  const DriftController({
    this.ignoreThresholdMs = PlayerConfig.driftIgnoreMs,
    this.hardSeekThresholdMs = PlayerConfig.driftRateNudgeMaxMs,
    this.nudgeFactor = PlayerConfig.driftRateNudgeFactor,
  });

  final int ignoreThresholdMs;
  final int hardSeekThresholdMs;
  final double nudgeFactor;

  DriftDecision evaluate({
    required int expectedPositionMs,
    required int actualPositionMs,
    required double baseRate,
    required double currentPlayerRate,
    int manualOffsetMs = 0,
    bool playing = true,
  }) {
    final targetPos = (expectedPositionMs + manualOffsetMs).clamp(0, 864000000);
    final drift = actualPositionMs - targetPos;
    final absDrift = drift.abs();

    if (!playing) {
      if (absDrift >= hardSeekThresholdMs) {
        return DriftDecision(
          type: DriftActionType.hardSeek,
          driftMs: drift,
          targetPositionMs: targetPos,
        );
      }
      return DriftDecision(type: DriftActionType.none, driftMs: drift);
    }

    if (absDrift < ignoreThresholdMs) {
      if ((currentPlayerRate - baseRate).abs() > 0.005) {
        return DriftDecision(
          type: DriftActionType.restoreRate,
          driftMs: drift,
          targetRate: baseRate,
        );
      }
      return DriftDecision(type: DriftActionType.none, driftMs: drift);
    }

    if (absDrift < hardSeekThresholdMs) {
      // If ahead (drift > 0), slow down; if behind (drift < 0), speed up.
      final multiplier = drift > 0 ? (1.0 - nudgeFactor) : (1.0 + nudgeFactor);
      final adjusted = (baseRate * multiplier).clamp(0.25, 4.0);
      return DriftDecision(
        type: DriftActionType.nudgeRate,
        driftMs: drift,
        targetRate: adjusted,
      );
    }

    return DriftDecision(
      type: DriftActionType.hardSeek,
      driftMs: drift,
      targetPositionMs: targetPos,
    );
  }
}
