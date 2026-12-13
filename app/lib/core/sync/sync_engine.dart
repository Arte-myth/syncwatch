import 'dart:async';

import '../player/player_config.dart';
import '../protocol/protocol_models.dart';
import '../../features/room/data/room_client.dart';
import '../../features/sources/playback_source.dart';
import 'clock_sync.dart';
import 'drift_controller.dart';

/// Source-agnostic sync coordinator connecting [RoomClient] and a
/// [PlaybackSource].
///
/// Implements Section 7:
/// - NTP-style clock sync (`ClockSync`)
/// - 500 ms drift correction poll (`DriftController`)
/// - Programmatic-change guard (`applyRemoteAction`) to prevent feedback loops
/// - Debounced scrubbing + ±10 s skip as absolute seek
/// - Buffering state reporting & late-join/reconnect seek
class SyncEngine {
  SyncEngine({
    required this.client,
    required this.applyRemoteAction,
    this.driftController = const DriftController(),
    this.onStateChanged,
    this.onLocalDriftUpdated,
    this.onSourceRequired,
  }) {
    clockSync = ClockSync(
      sendPing: (sentMs) => client.send({
        'type': 'ping',
        'clientSentMs': sentMs,
      }),
    );
  }

  final RoomClient client;
  final Future<void> Function(Future<void> Function() action) applyRemoteAction;
  final DriftController driftController;
  final void Function(PlaybackStateModel state)? onStateChanged;
  final void Function(int driftMs)? onLocalDriftUpdated;
  final Future<void> Function(PlaybackStateModel state)? onSourceRequired;

  late final ClockSync clockSync;

  PlaybackSource? _source;
  StreamSubscription<SourceEvent>? _sourceEventSub;
  StreamSubscription<Map<String, dynamic>>? _msgSub;
  Timer? _driftTimer;
  Timer? _scrubDebounce;
  Timer? _telemetryTimer;

  PlaybackStateModel _serverState = const PlaybackStateModel();
  String? _loadedSourceId;
  int manualOffsetMs = 0;
  bool Function()? isSourceInAdBreak;
  double _currentAppliedRate = 1.0;
  int _lastDriftMs = 0;
  bool _lastBuffering = false;

  PlaybackStateModel get serverState => _serverState;
  int get lastDriftMs => _lastDriftMs;

  void start() {
    _msgSub?.cancel();
    _msgSub = client.messageStream.listen(_handleMessage);
    clockSync.start();

    _driftTimer?.cancel();
    _driftTimer = Timer.periodic(
      const Duration(milliseconds: PlayerConfig.driftPollIntervalMs),
      (_) => _pollDrift(),
    );

    _telemetryTimer?.cancel();
    _telemetryTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) {
        client.send({
          'type': 'settings',
          'driftMs': _lastDriftMs,
          'connectionQuality': clockSync.connectionQuality.name,
        });
      },
    );
  }

  Future<void> attachSource(
    PlaybackSource source, {
    required String sourceId,
  }) async {
    if (!identical(_source, source)) {
      await _sourceEventSub?.cancel();
      await _source?.dispose();
      _source = source;
      _sourceEventSub = source.events.listen(_handleSourceEvent);
    }
    _loadedSourceId = sourceId;
    await _syncToServerState(forceSeek: true);
  }

  void _handleMessage(Map<String, dynamic> msg) {
    switch (msg['type'] as String?) {
      case 'pong':
        final sent = (msg['clientSentMs'] as num?)?.toInt();
        final serverTime = (msg['serverTimeMs'] as num?)?.toInt();
        if (sent != null && serverTime != null) {
          clockSync.onPong(clientSentMs: sent, serverTimeMs: serverTime);
        }
        break;
      case 'welcome':
        final rawState = msg['state'];
        if (rawState is Map<String, dynamic>) {
          _onServerState(PlaybackStateModel.fromJson(rawState), isInitial: true);
        }
        break;
      case 'state':
        _onServerState(PlaybackStateModel.fromJson(msg), isInitial: false);
        break;
    }
  }

  Future<void> _onServerState(
    PlaybackStateModel next, {
    required bool isInitial,
  }) async {
    if (!isInitial && next.seq < _serverState.seq) {
      return;
    }

    final prevSourceId = _serverState.sourceId;
    final wasPlaying = _serverState.playing;
    _serverState = next;
    onStateChanged?.call(next);

    if (next.sourceId != null &&
        next.sourceId != prevSourceId &&
        next.sourceId != _loadedSourceId) {
      if (onSourceRequired != null) {
        await onSourceRequired!(next);
      }
      return;
    }

    await _syncToServerState(
      forceSeek: isInitial || (wasPlaying != next.playing),
    );
  }

  Future<void> _syncToServerState({bool forceSeek = false}) async {
    final source = _source;
    if (source == null || _serverState.sourceId == null) return;

    final expected = _serverState.expectedPositionMs(clockSync.serverNowMs);
    final decision = driftController.evaluate(
      expectedPositionMs: expected,
      actualPositionMs: source.position.inMilliseconds,
      baseRate: _serverState.rate,
      currentPlayerRate: _currentAppliedRate,
      manualOffsetMs: manualOffsetMs,
      playing: _serverState.playing,
    );

    _lastDriftMs = decision.driftMs;
    onLocalDriftUpdated?.call(_lastDriftMs);

    await applyRemoteAction(() async {
      if (_serverState.playing) {
        if (forceSeek || decision.type == DriftActionType.hardSeek) {
          final target = decision.targetPositionMs ??
              (expected + manualOffsetMs).clamp(0, 864000000);
          await source.seek(Duration(milliseconds: target));
        }
        if ((_currentAppliedRate - _serverState.rate).abs() > 0.005) {
          _currentAppliedRate = _serverState.rate;
          await source.setRate(_serverState.rate);
        }
        await source.play();
      } else {
        await source.pause();
        if (forceSeek || decision.type == DriftActionType.hardSeek) {
          final target = decision.targetPositionMs ??
              (expected + manualOffsetMs).clamp(0, 864000000);
          await source.seek(Duration(milliseconds: target));
        }
      }
    });
  }

  Future<void> forceResync() => _syncToServerState(forceSeek: true);

  Future<void> _pollDrift() async {
    final source = _source;
    if (source == null || _serverState.sourceId == null) return;
    if (!_serverState.playing) return;
    if (isSourceInAdBreak?.call() ?? false) return;

    final expected = _serverState.expectedPositionMs(clockSync.serverNowMs);
    final decision = driftController.evaluate(
      expectedPositionMs: expected,
      actualPositionMs: source.position.inMilliseconds,
      baseRate: _serverState.rate,
      currentPlayerRate: _currentAppliedRate,
      manualOffsetMs: manualOffsetMs,
      playing: true,
    );

    _lastDriftMs = decision.driftMs;
    onLocalDriftUpdated?.call(_lastDriftMs);

    switch (decision.type) {
      case DriftActionType.none:
        return;
      case DriftActionType.restoreRate:
      case DriftActionType.nudgeRate:
        final nextRate = decision.targetRate ?? _serverState.rate;
        if ((nextRate - _currentAppliedRate).abs() > 0.005) {
          _currentAppliedRate = nextRate;
          await applyRemoteAction(() => source.setRate(nextRate));
        }
        return;
      case DriftActionType.hardSeek:
        final target = decision.targetPositionMs ?? expected;
        await applyRemoteAction(() async {
          if ((_currentAppliedRate - _serverState.rate).abs() > 0.005) {
            _currentAppliedRate = _serverState.rate;
            await source.setRate(_serverState.rate);
          }
          await source.seek(Duration(milliseconds: target));
        });
        return;
    }
  }

  void _handleSourceEvent(SourceEvent event) {
    if (event.type == SourceEventType.bufferingChanged) {
      final buf = event.boolValue ?? false;
      if (buf != _lastBuffering) {
        _lastBuffering = buf;
        client.send({'type': 'buffering', 'isBuffering': buf});
      }
    }
  }

  // ── User playback intent commands (sent to server) ──────────────────────

  void togglePlayPause() {
    if (_serverState.playing) {
      client.send({'type': 'cmd.pause'});
    } else {
      client.send({'type': 'cmd.play'});
    }
  }

  void seekDebounced(Duration position) {
    _scrubDebounce?.cancel();
    _scrubDebounce = Timer(const Duration(milliseconds: 140), () {
      final ms = position.inMilliseconds < 0 ? 0 : position.inMilliseconds;
      client.send({'type': 'cmd.seek', 'positionMs': ms});
    });
  }

  void seekImmediate(Duration position) {
    _scrubDebounce?.cancel();
    final ms = position.inMilliseconds < 0 ? 0 : position.inMilliseconds;
    client.send({'type': 'cmd.seek', 'positionMs': ms});
  }

  /// Section 7: Skip ±10 s is sent as an absolute seek computed from the
  /// current expected position.
  void skipSeconds(int deltaSeconds) {
    final currentExpected = _serverState.expectedPositionMs(
      clockSync.serverNowMs,
    );
    final target = (currentExpected + deltaSeconds * 1000).clamp(0, 864000000);
    client.send({'type': 'cmd.seek', 'positionMs': target});
  }

  void setRate(double rate) {
    client.send({'type': 'cmd.rate', 'rate': rate.clamp(0.25, 4.0)});
  }

  void setSource({
    required String sourceId,
    required SourceType sourceType,
    Map<String, dynamic> meta = const {},
  }) {
    client.send({
      'type': 'cmd.setSource',
      'sourceId': sourceId,
      'sourceType': sourceType.name,
      'meta': meta,
    });
  }

  Future<void> dispose() async {
    _driftTimer?.cancel();
    _scrubDebounce?.cancel();
    _telemetryTimer?.cancel();
    clockSync.stop();
    await _msgSub?.cancel();
    await _sourceEventSub?.cancel();
    await _source?.dispose();
    _source = null;
  }
}
