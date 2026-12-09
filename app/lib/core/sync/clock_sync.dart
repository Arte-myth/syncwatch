import 'dart:async';

import '../protocol/protocol_models.dart';

/// Single NTP-style clock sample.
class ClockSample {
  const ClockSample({
    required this.rttMs,
    required this.offsetMs,
  });

  final int rttMs;
  final double offsetMs;
}

/// Estimates clock offset (`serverTimeMs = localTimeMs + offsetMs`) using
/// 8 ping/pong rounds on connect and every 30 s, filtering by lowest RTT.
class ClockSync {
  ClockSync({
    required this.sendPing,
    int Function()? localNowMs,
  }) : _now = localNowMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  final void Function(int clientSentMs) sendPing;
  final int Function() _now;

  static const int roundsPerBurst = 8;
  static const Duration burstInterval = Duration(seconds: 30);

  double _offsetMs = 0.0;
  int _medianRttMs = 0;
  final List<ClockSample> _burstSamples = [];
  Timer? _periodicTimer;
  Timer? _burstStepTimer;
  int _pendingPings = 0;

  double get offsetMs => _offsetMs;
  int get medianRttMs => _medianRttMs;
  int get serverNowMs => (_now() + _offsetMs).round();

  ConnectionQuality get connectionQuality {
    if (_medianRttMs < 100) return ConnectionQuality.good;
    if (_medianRttMs < 250) return ConnectionQuality.fair;
    return ConnectionQuality.poor;
  }

  void start() {
    stop();
    runBurst();
    _periodicTimer = Timer.periodic(burstInterval, (_) => runBurst());
  }

  void runBurst() {
    _burstStepTimer?.cancel();
    _burstSamples.clear();
    _pendingPings = 0;

    void sendNext() {
      if (_pendingPings >= roundsPerBurst) return;
      _pendingPings++;
      sendPing(_now());
      if (_pendingPings < roundsPerBurst) {
        _burstStepTimer = Timer(const Duration(milliseconds: 80), sendNext);
      }
    }

    sendNext();
  }

  void onPong({
    required int clientSentMs,
    required int serverTimeMs,
  }) {
    final clientRecvMs = _now();
    final rtt = (clientRecvMs - clientSentMs).clamp(0, 60000);
    final midpoint = clientSentMs + rtt / 2.0;
    final offset = serverTimeMs - midpoint;
    _burstSamples.add(ClockSample(rttMs: rtt, offsetMs: offset));

    if (_burstSamples.length >= 2) {
      final est = estimateFromSamples(_burstSamples);
      _offsetMs = est.offsetMs;
      _medianRttMs = est.medianRttMs;
    }
  }

  /// Pure estimator exposed for unit testing.
  static ({double offsetMs, int medianRttMs}) estimateFromSamples(
    List<ClockSample> samples,
  ) {
    if (samples.isEmpty) return (offsetMs: 0.0, medianRttMs: 0);
    final sortedByRtt = [...samples]..sort((a, b) => a.rttMs.compareTo(b.rttMs));
    final keepCount = (sortedByRtt.length / 2).ceil().clamp(1, sortedByRtt.length);
    final best = sortedByRtt.take(keepCount).toList();

    final offsets = best.map((s) => s.offsetMs).toList()..sort();
    final rtts = best.map((s) => s.rttMs).toList()..sort();

    final mid = offsets.length ~/ 2;
    final medianOffset = offsets.length.isOdd
        ? offsets[mid]
        : (offsets[mid - 1] + offsets[mid]) / 2.0;
    final medianRtt = rtts[rtts.length ~/ 2];

    return (offsetMs: medianOffset, medianRttMs: medianRtt);
  }

  void stop() {
    _periodicTimer?.cancel();
    _burstStepTimer?.cancel();
  }
}
