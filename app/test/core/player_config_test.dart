import 'package:flutter_test/flutter_test.dart';

// Unit tests for PlayerConfig constants (pure Dart, no native libs needed).
import 'package:syncwatch/core/player/player_config.dart';

void main() {
  group('PlayerConfig constants', () {
    test('drift thresholds are ordered correctly', () {
      expect(PlayerConfig.driftIgnoreMs, lessThan(PlayerConfig.driftRateNudgeMaxMs));
    });

    test('rate nudge factor is a small positive percentage', () {
      expect(PlayerConfig.driftRateNudgeFactor, greaterThan(0.0));
      expect(PlayerConfig.driftRateNudgeFactor, lessThan(0.1));
    });

    test('drift poll interval is positive', () {
      expect(PlayerConfig.driftPollIntervalMs, greaterThan(0));
    });

    test('hwdecDefault is non-empty', () {
      expect(PlayerConfig.hwdecDefault, isNotEmpty);
    });
  });
}
