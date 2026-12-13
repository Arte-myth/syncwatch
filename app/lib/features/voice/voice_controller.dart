import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:http/http.dart' as http;
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/player/player_controller.dart';

@pragma('vm:entry-point')
void voiceForegroundCallback() {
  FlutterForegroundTask.setTaskHandler(_VoiceForegroundHandler());
}

class _VoiceForegroundHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

enum VoiceConnectionPhase {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

@immutable
class VoiceStateSnapshot {
  const VoiceStateSnapshot({
    this.phase = VoiceConnectionPhase.disconnected,
    this.muted = true,
    this.localSpeaking = false,
    this.pushToTalk = false,
    this.pttKeyLabel = 'T',
    this.autoDuckEnabled = true,
    this.speakerphoneOn = false,
    this.isDucking = false,
    this.activeSpeakerIds = const {},
    this.participantVolumes = const {},
    this.audioInputs = const [],
    this.audioOutputs = const [],
    this.selectedInputId,
    this.selectedOutputId,
    this.errorMessage,
  });

  final VoiceConnectionPhase phase;
  final bool muted;
  final bool localSpeaking;
  final bool pushToTalk;
  final String pttKeyLabel;
  final bool autoDuckEnabled;
  final bool speakerphoneOn;
  final bool isDucking;
  final Set<String> activeSpeakerIds;
  final Map<String, double> participantVolumes;
  final List<MediaDevice> audioInputs;
  final List<MediaDevice> audioOutputs;
  final String? selectedInputId;
  final String? selectedOutputId;
  final String? errorMessage;

  VoiceStateSnapshot copyWith({
    VoiceConnectionPhase? phase,
    bool? muted,
    bool? localSpeaking,
    bool? pushToTalk,
    String? pttKeyLabel,
    bool? autoDuckEnabled,
    bool? speakerphoneOn,
    bool? isDucking,
    Set<String>? activeSpeakerIds,
    Map<String, double>? participantVolumes,
    List<MediaDevice>? audioInputs,
    List<MediaDevice>? audioOutputs,
    String? selectedInputId,
    String? selectedOutputId,
    String? errorMessage,
    bool clearError = false,
  }) {
    return VoiceStateSnapshot(
      phase: phase ?? this.phase,
      muted: muted ?? this.muted,
      localSpeaking: localSpeaking ?? this.localSpeaking,
      pushToTalk: pushToTalk ?? this.pushToTalk,
      pttKeyLabel: pttKeyLabel ?? this.pttKeyLabel,
      autoDuckEnabled: autoDuckEnabled ?? this.autoDuckEnabled,
      speakerphoneOn: speakerphoneOn ?? this.speakerphoneOn,
      isDucking: isDucking ?? this.isDucking,
      activeSpeakerIds: activeSpeakerIds ?? this.activeSpeakerIds,
      participantVolumes: participantVolumes ?? this.participantVolumes,
      audioInputs: audioInputs ?? this.audioInputs,
      audioOutputs: audioOutputs ?? this.audioOutputs,
      selectedInputId: selectedInputId ?? this.selectedInputId,
      selectedOutputId: selectedOutputId ?? this.selectedOutputId,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Manages the room's LiveKit audio connection, mute/push-to-talk, device selection,
/// per-participant remote audio gain, Android foreground service, Bluetooth routing,
/// and automatic movie volume ducking while participants speak.
class VoiceController extends ChangeNotifier {
  VoiceController({
    PlayerController? playerController,
    double Function()? getMovieVolume,
    Future<void> Function(double)? setMovieVolume,
    http.Client? httpClient,
    void Function({bool? muted, bool? speaking})? onSyncVoiceStatus,
  })  : _getMovieVolume =
            getMovieVolume ?? (() => playerController?.volume ?? 100.0),
        _setMovieVolume = setMovieVolume ??
            ((v) => playerController?.setVolume(v) ?? Future.value()),
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null,
        _onSyncVoiceStatus = onSyncVoiceStatus;

  static const _kHeadphonesTipKey = 'sw_voice_headphones_tip_shown';
  static const double _duckFactor = 0.35;

  final double Function() _getMovieVolume;
  final Future<void> Function(double) _setMovieVolume;
  final http.Client _http;
  final bool _ownsHttp;
  final void Function({bool? muted, bool? speaking})? _onSyncVoiceStatus;

  VoiceStateSnapshot _state = const VoiceStateSnapshot();
  VoiceStateSnapshot get state => _state;

  Room? _room;
  EventsListener<RoomEvent>? _listener;
  StreamSubscription<List<MediaDevice>>? _deviceSub;
  Timer? _unduckTimer;
  double? _preDuckPlayerVolume;
  bool _disposed = false;

  /// One-time tip recommending headphones to avoid acoustic echo.
  static Future<bool> shouldShowHeadphonesTip() async {
    final prefs = await SharedPreferences.getInstance();
    return !(prefs.getBool(_kHeadphonesTipKey) ?? false);
  }

  static Future<void> markHeadphonesTipShown() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kHeadphonesTipKey, true);
  }

  /// Resolves a configurable Windows push-to-talk label (T, V, G, CapsLock, AltLeft)
  /// to a [LogicalKeyboardKey].
  static LogicalKeyboardKey keyForLabel(String label) {
    return switch (label.toUpperCase()) {
      'V' => LogicalKeyboardKey.keyV,
      'G' => LogicalKeyboardKey.keyG,
      'B' => LogicalKeyboardKey.keyB,
      'ALT' => LogicalKeyboardKey.altLeft,
      _ => LogicalKeyboardKey.keyT,
    };
  }

  static const supportedPttKeys = ['T', 'V', 'G', 'B', 'Alt'];

  void updatePreferences({
    bool? autoDuckEnabled,
    String? pttKeyLabel,
  }) {
    final nextAutoDuck = autoDuckEnabled ?? _state.autoDuckEnabled;
    if (!nextAutoDuck && _state.isDucking) {
      _restoreDuckVolume();
    }
    _emit(
      _state.copyWith(
        autoDuckEnabled: nextAutoDuck,
        pttKeyLabel: pttKeyLabel ?? _state.pttKeyLabel,
      ),
    );
  }

  /// Joins LiveKit voice for [roomCode] after fetching a short-lived token
  /// from SyncWatch's server.
  Future<void> join({
    required String serverBaseUrl,
    required String roomCode,
    required String memberId,
    required String displayName,
    bool startMuted = true,
  }) async {
    if (_state.phase == VoiceConnectionPhase.connecting ||
        _state.phase == VoiceConnectionPhase.connected) {
      return;
    }

    _emit(
      _state.copyWith(
        phase: VoiceConnectionPhase.connecting,
        clearError: true,
      ),
    );

    if (Platform.isAndroid) {
      final granted = await _ensureAndroidPermissions();
      if (!granted) {
        _emit(
          _state.copyWith(
            phase: VoiceConnectionPhase.error,
            errorMessage:
                'Microphone permission is required to join voice chat.',
          ),
        );
        return;
      }
      await _startAndroidForegroundService(roomCode);
    }

    try {
      final base = serverBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final resp = await _http
          .post(
            Uri.parse('$base/rooms/${roomCode.trim().toUpperCase()}/livekit-token'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'memberId': memberId,
              'displayName': displayName,
            }),
          )
          .timeout(const Duration(seconds: 8));

      if (resp.statusCode != 200) {
        throw Exception('Voice token request failed (HTTP ${resp.statusCode})');
      }

      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final token = json['token'] as String? ?? '';
      final url = json['url'] as String? ?? '';
      if (token.isEmpty || url.isEmpty) {
        throw Exception('Invalid voice token response from server');
      }

      final room = Room(
        roomOptions: const RoomOptions(
          defaultAudioCaptureOptions: AudioCaptureOptions(
            echoCancellation: true,
            noiseSuppression: true,
            autoGainControl: true,
          ),
        ),
      );
      _room = room;
      _attachRoomListeners(room);

      await room.connect(url, token);

      if (Platform.isAndroid) {
        // Default to non-speakerphone so wired headsets or Bluetooth SCO route naturally.
        await AudioManager.instance.setSpeakerOutputPreferred(
          _state.speakerphoneOn,
        );
      }

      await refreshDevices();
      _listenDeviceChanges();

      final effectiveMuted = _state.pushToTalk ? true : startMuted;
      await setMuted(effectiveMuted);

      _emit(
        _state.copyWith(
          phase: VoiceConnectionPhase.connected,
          muted: effectiveMuted,
          clearError: true,
        ),
      );
    } on Exception catch (e) {
      await _cleanupRoom();
      await _stopAndroidForegroundService();
      _emit(
        _state.copyWith(
          phase: VoiceConnectionPhase.error,
          errorMessage: 'Voice connection failed: $e',
        ),
      );
    }
  }

  Future<void> leave() async {
    _unduckTimer?.cancel();
    _restoreDuckVolume();
    await _cleanupRoom();
    await _stopAndroidForegroundService();
    _onSyncVoiceStatus?.call(muted: true, speaking: false);
    _emit(
      _state.copyWith(
        phase: VoiceConnectionPhase.disconnected,
        muted: true,
        localSpeaking: false,
        activeSpeakerIds: const {},
        clearError: true,
      ),
    );
  }

  Future<void> setMuted(bool muted) async {
    final room = _room;
    if (room != null) {
      await room.localParticipant?.setMicrophoneEnabled(!muted);
    }
    _onSyncVoiceStatus?.call(
      muted: muted,
      speaking: muted ? false : _state.localSpeaking,
    );
    _emit(
      _state.copyWith(
        muted: muted,
        localSpeaking: muted ? false : _state.localSpeaking,
      ),
    );
  }

  Future<void> toggleMute() => setMuted(!_state.muted);

  Future<void> setPushToTalk(bool enabled) async {
    _emit(_state.copyWith(pushToTalk: enabled));
    if (enabled && !_state.muted) {
      await setMuted(true);
    }
  }

  Future<void> setPushToTalkPressed(bool pressed) async {
    if (!_state.pushToTalk) return;
    if (_state.phase != VoiceConnectionPhase.connected) return;
    await setMuted(!pressed);
  }

  Future<void> setSpeakerphonePreferred(bool preferSpeaker) async {
    _emit(_state.copyWith(speakerphoneOn: preferSpeaker));
    if (Platform.isAndroid) {
      await AudioManager.instance.setSpeakerOutputPreferred(preferSpeaker);
    }
  }

  Future<void> setParticipantVolume(String participantId, double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    final updated = Map<String, double>.from(_state.participantVolumes)
      ..[participantId] = clamped;
    _emit(_state.copyWith(participantVolumes: updated));
    await _applyVolumeForParticipant(participantId, clamped);
  }

  Future<void> _applyVolumeForParticipant(
    String participantId,
    double volume,
  ) async {
    final participant = _room?.remoteParticipants[participantId];
    if (participant == null) return;
    for (final pub in participant.audioTrackPublications) {
      final track = pub.track;
      if (track is RemoteAudioTrack) {
        await rtc.Helper.setVolume(volume, track.mediaStreamTrack);
      }
    }
  }

  Future<void> refreshDevices() async {
    try {
      final inputs = await Hardware.instance.audioInputs();
      final outputs = await Hardware.instance.audioOutputs();
      _emit(
        _state.copyWith(
          audioInputs: inputs,
          audioOutputs: outputs,
          selectedInputId: Hardware.instance.selectedAudioInput?.deviceId ??
              inputs.firstOrNull?.deviceId,
          selectedOutputId: Hardware.instance.selectedAudioOutput?.deviceId ??
              outputs.firstOrNull?.deviceId,
        ),
      );
    } on Exception catch (_) {
      // Headless / test environments without native audio enumeration.
    }
  }

  Future<void> selectAudioInput(MediaDevice device) async {
    await Hardware.instance.selectAudioInput(device);
    _emit(_state.copyWith(selectedInputId: device.deviceId));
  }

  Future<void> selectAudioOutput(MediaDevice device) async {
    await Hardware.instance.selectAudioOutput(device);
    _emit(_state.copyWith(selectedOutputId: device.deviceId));
  }

  void _listenDeviceChanges() {
    _deviceSub?.cancel();
    _deviceSub = Hardware.instance.onDeviceChange.stream.listen((devices) {
      if (_disposed) return;
      final inputs = devices.where((d) => d.kind == 'audioinput').toList();
      final outputs = devices.where((d) => d.kind == 'audiooutput').toList();
      _emit(_state.copyWith(audioInputs: inputs, audioOutputs: outputs));
    });
  }

  void _attachRoomListeners(Room room) {
    _listener?.dispose();
    final listener = room.createListener();
    _listener = listener;

    listener.on<ActiveSpeakersChangedEvent>((event) {
      final localId = room.localParticipant?.identity;
      final ids = event.speakers.map((s) => s.identity).toSet();
      final localSpeaking = localId != null && ids.contains(localId) && !_state.muted;
      _onSyncVoiceStatus?.call(speaking: localSpeaking);
      _emit(
        _state.copyWith(
          activeSpeakerIds: ids,
          localSpeaking: localSpeaking,
        ),
      );
      _handleAutoDuck(ids.isNotEmpty);
    });

    listener.on<TrackSubscribedEvent>((event) {
      final vol = _state.participantVolumes[event.participant.identity];
      if (vol != null && event.track is RemoteAudioTrack) {
        unawaited(
          rtc.Helper.setVolume(
            vol,
            (event.track as RemoteAudioTrack).mediaStreamTrack,
          ),
        );
      }
    });

    listener.on<RoomReconnectingEvent>((_) {
      _emit(_state.copyWith(phase: VoiceConnectionPhase.reconnecting));
    });

    listener.on<RoomReconnectedEvent>((_) {
      _emit(_state.copyWith(phase: VoiceConnectionPhase.connected));
    });

    listener.on<RoomDisconnectedEvent>((_) {
      if (_state.phase != VoiceConnectionPhase.disconnected) {
        _restoreDuckVolume();
        _emit(
          _state.copyWith(
            phase: VoiceConnectionPhase.disconnected,
            activeSpeakerIds: const {},
            localSpeaking: false,
          ),
        );
      }
    });
  }

  /// Pure helper used directly and in unit tests to verify auto-duck behavior.
  @visibleForTesting
  void handleSpeakersChangedForTest(Set<String> speakerIds) {
    _emit(_state.copyWith(activeSpeakerIds: speakerIds));
    _handleAutoDuck(speakerIds.isNotEmpty);
  }

  void _handleAutoDuck(bool someoneSpeaking) {
    if (!_state.autoDuckEnabled) return;
    if (someoneSpeaking) {
      _unduckTimer?.cancel();
      if (!_state.isDucking) {
        _preDuckPlayerVolume = _getMovieVolume();
        final ducked = (_preDuckPlayerVolume! * _duckFactor).clamp(0.0, 200.0);
        unawaited(_setMovieVolume(ducked));
        _emit(_state.copyWith(isDucking: true));
      }
    } else if (_state.isDucking) {
      _unduckTimer?.cancel();
      _unduckTimer = Timer(const Duration(milliseconds: 450), _restoreDuckVolume);
    }
  }

  void _restoreDuckVolume() {
    _unduckTimer?.cancel();
    final target = _preDuckPlayerVolume;
    _preDuckPlayerVolume = null;
    if (_state.isDucking) {
      if (target != null) {
        unawaited(_setMovieVolume(target));
      }
      _emit(_state.copyWith(isDucking: false));
    }
  }

  Future<bool> _ensureAndroidPermissions() async {
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) return false;
    // Request optional Bluetooth connect (Android 12+) & notification (Android 13+)
    // so Bluetooth headsets and foreground service notifications work smoothly.
    await Permission.bluetoothConnect.request();
    await Permission.notification.request();
    return true;
  }

  Future<void> _startAndroidForegroundService(String roomCode) async {
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'syncwatch_voice',
        channelName: 'SyncWatch Voice Chat',
        channelDescription:
            'Keeps voice chat active while watching or backgrounded.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
      ),
    );

    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(
        notificationTitle: 'SyncWatch Voice Active',
        notificationText: 'Connected to room $roomCode',
      );
      return;
    }

    await FlutterForegroundTask.startService(
      serviceId: 4010,
      serviceTypes: const [ForegroundServiceTypes.microphone],
      notificationTitle: 'SyncWatch Voice Active',
      notificationText: 'Connected to room $roomCode',
      callback: voiceForegroundCallback,
    );
  }

  Future<void> _stopAndroidForegroundService() async {
    if (!Platform.isAndroid) return;
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.stopService();
    }
  }

  Future<void> _cleanupRoom() async {
    await _deviceSub?.cancel();
    _deviceSub = null;
    await _listener?.dispose();
    _listener = null;
    final room = _room;
    _room = null;
    if (room != null) {
      await room.disconnect();
      await room.dispose();
    }
  }

  void _emit(VoiceStateSnapshot next) {
    _state = next;
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _unduckTimer?.cancel();
    unawaited(_cleanupRoom());
    unawaited(_stopAndroidForegroundService());
    if (_ownsHttp) _http.close();
    super.dispose();
  }
}
