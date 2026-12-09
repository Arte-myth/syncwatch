import 'package:flutter_test/flutter_test.dart';
import 'package:syncwatch/core/protocol/protocol_models.dart';
import 'package:syncwatch/core/sync/clock_sync.dart';
import 'package:syncwatch/core/sync/drift_controller.dart';

void main() {
  group('ClockSync.estimateFromSamples', () {
    test('filters high-RTT outliers and picks lowest-RTT median offset', () {
      final samples = [
        const ClockSample(rttMs: 20, offsetMs: 100),
        const ClockSample(rttMs: 24, offsetMs: 104),
        const ClockSample(rttMs: 30, offsetMs: 98),
        const ClockSample(rttMs: 18, offsetMs: 102),
        // High-RTT jitter spikes should be ignored
        const ClockSample(rttMs: 420, offsetMs: 350),
        const ClockSample(rttMs: 380, offsetMs: -120),
        const ClockSample(rttMs: 290, offsetMs: 260),
        const ClockSample(rttMs: 310, offsetMs: 280),
      ];

      final res = ClockSync.estimateFromSamples(samples);
      expect(res.offsetMs, closeTo(101.0, 2.0));
      expect(res.medianRttMs, lessThanOrEqualTo(30));
    });
  });

  group('DriftController', () {
    const controller = DriftController();

    test('ignores drift under 40 ms and restores base rate if nudged', () {
      final d1 = controller.evaluate(
        expectedPositionMs: 10000,
        actualPositionMs: 10025,
        baseRate: 1.0,
        currentPlayerRate: 1.0,
      );
      expect(d1.type, DriftActionType.none);

      final d2 = controller.evaluate(
        expectedPositionMs: 10000,
        actualPositionMs: 10010,
        baseRate: 1.0,
        currentPlayerRate: 1.03,
      );
      expect(d2.type, DriftActionType.restoreRate);
      expect(d2.targetRate, 1.0);
    });

    test('nudges playback rate by +/-3% when drift is between 40 and 400 ms', () {
      // Behind by 120 ms -> speed up (+3%)
      final behind = controller.evaluate(
        expectedPositionMs: 10000,
        actualPositionMs: 9880,
        baseRate: 1.0,
        currentPlayerRate: 1.0,
      );
      expect(behind.type, DriftActionType.nudgeRate);
      expect(behind.targetRate, closeTo(1.03, 0.001));

      // Ahead by 150 ms -> slow down (-3%)
      final ahead = controller.evaluate(
        expectedPositionMs: 10000,
        actualPositionMs: 10150,
        baseRate: 1.0,
        currentPlayerRate: 1.0,
      );
      expect(ahead.type, DriftActionType.nudgeRate);
      expect(ahead.targetRate, closeTo(0.97, 0.001));
    });

    test('hard seeks when drift >= 400 ms and respects manual offset', () {
      final seek = controller.evaluate(
        expectedPositionMs: 10000,
        actualPositionMs: 10500,
        baseRate: 1.0,
        currentPlayerRate: 1.0,
      );
      expect(seek.type, DriftActionType.hardSeek);
      expect(seek.targetPositionMs, 10000);

      // With +200 ms manual audio offset, 10215 ms is only +15 ms drift -> ignore
      final offsetOk = controller.evaluate(
        expectedPositionMs: 10000,
        actualPositionMs: 10215,
        baseRate: 1.0,
        currentPlayerRate: 1.0,
        manualOffsetMs: 200,
      );
      expect(offsetOk.type, DriftActionType.none);
    });
  });

  group('PlaybackStateModel', () {
    test('extrapolates expected position while playing and stays fixed when paused', () {
      const playingState = PlaybackStateModel(
        seq: 3,
        playing: true,
        positionMs: 5000,
        rate: 1.5,
        serverTimeMs: 100000,
      );
      expect(playingState.expectedPositionMs(102000), 8000);

      const pausedState = PlaybackStateModel(
        seq: 4,
        playing: false,
        positionMs: 5000,
        rate: 1.5,
        serverTimeMs: 100000,
      );
      expect(pausedState.expectedPositionMs(105000), 5000);
    });
  });
}
