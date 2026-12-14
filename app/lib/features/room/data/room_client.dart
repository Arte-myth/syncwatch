import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../core/protocol/protocol_models.dart';

enum RoomConnectionPhase {
  disconnected,
  connecting,
  connected,
  reconnecting,
}

/// REST + WebSocket client for room creation, lookup, joining, auto-reconnect
/// with exponential backoff + resumeToken, and sending typed protocol commands.
class RoomClient {
  RoomClient({
    required this.serverBaseUrl,
    http.Client? httpClient,
    this.keepaliveInterval = const Duration(minutes: 4),
  }) : _http = httpClient ?? http.Client();

  final String serverBaseUrl;
  final http.Client _http;
  final Duration keepaliveInterval;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _reconnectTimer;
  Timer? _keepaliveTimer;
  bool _explicitlyClosed = false;
  int _reconnectAttempts = 0;

  String? _roomCode;
  String? _displayName;
  String? _color;
  String? _password;
  String? _resumeToken;
  String? _memberId;

  final _phaseCtrl = StreamController<RoomConnectionPhase>.broadcast();
  final _messagesCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();

  Stream<RoomConnectionPhase> get phaseStream => _phaseCtrl.stream;
  Stream<Map<String, dynamic>> get messageStream => _messagesCtrl.stream;
  Stream<String> get errorStream => _errorCtrl.stream;

  String? get memberId => _memberId;
  String? get resumeToken => _resumeToken;
  String? get roomCode => _roomCode;

  Uri _httpUri(String path) {
    final base = serverBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base$path');
  }

  Uri _wsUri() {
    final base = serverBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final wsBase = base
        .replaceFirst(RegExp(r'^https://'), 'wss://')
        .replaceFirst(RegExp(r'^http://'), 'ws://');
    return Uri.parse('$wsBase/ws');
  }

  Future<RoomLookupResult> createRoom({
    String? password,
    int maxMembers = 8,
    ControlMode controlMode = ControlMode.everyone,
    bool waitForEveryone = true,
  }) async {
    final resp = await _http
        .post(
          _httpUri('/rooms'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            if (password != null && password.isNotEmpty) 'password': password,
            'maxMembers': maxMembers,
            'controlMode': controlMode.name,
            'waitForEveryone': waitForEveryone,
          }),
        )
        .timeout(const Duration(seconds: 8));

    if (resp.statusCode != 201) {
      throw Exception('Failed to create room (HTTP ${resp.statusCode})');
    }

    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    return RoomLookupResult(
      exists: true,
      code: json['code'] as String? ?? '',
      passwordRequired: json['passwordRequired'] as bool? ?? false,
      maxMembers: (json['maxMembers'] as num?)?.toInt() ?? 8,
      controlMode: ControlMode.parse(json['controlMode'] as String?),
      waitForEveryone: json['waitForEveryone'] as bool? ?? true,
    );
  }

  Future<RoomLookupResult> lookupRoom(String code) async {
    final normalized = code.trim().toUpperCase();
    final resp = await _http
        .get(_httpUri('/rooms/$normalized'))
        .timeout(const Duration(seconds: 8));

    if (resp.statusCode == 404) {
      return const RoomLookupResult(exists: false);
    }
    if (resp.statusCode != 200) {
      throw Exception('Room lookup failed (HTTP ${resp.statusCode})');
    }

    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    return RoomLookupResult(
      exists: json['exists'] as bool? ?? false,
      code: json['code'] as String? ?? normalized,
      passwordRequired: json['passwordRequired'] as bool? ?? false,
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 0,
      maxMembers: (json['maxMembers'] as num?)?.toInt() ?? 8,
      controlMode: ControlMode.parse(json['controlMode'] as String?),
      waitForEveryone: json['waitForEveryone'] as bool? ?? true,
    );
  }

  Future<void> connect({
    required String roomCode,
    required String displayName,
    String? color,
    String? password,
  }) async {
    _explicitlyClosed = false;
    _roomCode = roomCode.trim().toUpperCase();
    _displayName = displayName.trim();
    _color = color;
    _password = password;
    _reconnectAttempts = 0;

    await _openSocket(isReconnect: false);
  }

  Future<void> _openSocket({required bool isReconnect}) async {
    _reconnectTimer?.cancel();
    await _wsSub?.cancel();
    await _channel?.sink.close();

    _phaseCtrl.add(
      isReconnect
          ? RoomConnectionPhase.reconnecting
          : RoomConnectionPhase.connecting,
    );

    try {
      final channel = WebSocketChannel.connect(_wsUri());
      await channel.ready;
      _channel = channel;

      _wsSub = channel.stream.listen(
        _onRawMessage,
        onDone: _onSocketClosed,
        onError: (Object err) {
          _errorCtrl.add('WebSocket error: $err');
        },
      );

      send({
        'type': 'hello',
        'v': protocolVersion,
        'displayName': _displayName ?? 'Viewer',
        if (_color != null) 'color': _color,
        'roomCode': _roomCode ?? '',
        if (_password != null && _password!.isNotEmpty) 'password': _password,
        if (_resumeToken != null) 'resumeToken': _resumeToken,
      });
    } on Exception catch (e) {
      _errorCtrl.add('Connection failed: $e');
      _scheduleReconnect();
    }
  }

  void _onRawMessage(dynamic raw) {
    try {
      final decoded = jsonDecode(raw as String);
      if (decoded is! Map<String, dynamic>) return;

      final type = decoded['type'] as String?;
      if (type == 'welcome') {
        _memberId = decoded['memberId'] as String?;
        _resumeToken = decoded['resumeToken'] as String?;
        _reconnectAttempts = 0;
        _startKeepalive();
        _phaseCtrl.add(RoomConnectionPhase.connected);
      } else if (type == 'error') {
        final code = decoded['code'] as String? ?? 'ERROR';
        final msg = decoded['message'] as String? ?? code;
        _errorCtrl.add(msg);
        if (code == 'WRONG_PASSWORD' ||
            code == 'ROOM_NOT_FOUND' ||
            code == 'ROOM_FULL' ||
            code == 'VERSION_MISMATCH') {
          _explicitlyClosed = true;
          _keepaliveTimer?.cancel();
          _keepaliveTimer = null;
        }
      }

      _messagesCtrl.add(decoded);
    } on FormatException catch (e) {
      if (kDebugMode) {
        // ignore: avoid_print
        print('[RoomClient] invalid JSON: $e');
      }
    }
  }

  void _onSocketClosed() {
    if (_explicitlyClosed) {
      _phaseCtrl.add(RoomConnectionPhase.disconnected);
      return;
    }
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_explicitlyClosed || _roomCode == null) return;
    _phaseCtrl.add(RoomConnectionPhase.reconnecting);

    final expSeconds = min(15, pow(2, _reconnectAttempts).toInt());
    final delayMs = max(500, expSeconds * 500);
    _reconnectAttempts++;

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!_explicitlyClosed) {
        _openSocket(isReconnect: true);
      }
    });
  }

  void send(Map<String, dynamic> payload) {
    final ch = _channel;
    if (ch == null) return;
    ch.sink.add(jsonEncode({'v': protocolVersion, ...payload}));
  }

  void sendChat(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    send({'type': 'chat', 'text': trimmed});
  }

  void sendReaction(String emoji) {
    send({'type': 'chat', 'reactionEmoji': emoji});
  }

  void sendTyping(bool isTyping) {
    send({'type': 'typing', 'isTyping': isTyping});
  }

  void _startKeepalive() {
    _keepaliveTimer?.cancel();
    _keepaliveTimer = Timer.periodic(keepaliveInterval, (_) {
      _sendKeepalive();
    });
  }

  @visibleForTesting
  void startKeepaliveForTest() => _startKeepalive();

  @visibleForTesting
  bool get isKeepaliveActive => _keepaliveTimer?.isActive ?? false;

  Future<void> _sendKeepalive() async {
    try {
      await _http.get(_httpUri('/health')).timeout(const Duration(seconds: 6));
    } catch (_) {
      // Best-effort keepalive; WebSocket reconnect handles actual drops.
    }
  }

  Future<void> disconnect() async {
    _explicitlyClosed = true;
    _reconnectTimer?.cancel();
    _keepaliveTimer?.cancel();
    _keepaliveTimer = null;
    await _wsSub?.cancel();
    await _channel?.sink.close();
    _channel = null;
    _phaseCtrl.add(RoomConnectionPhase.disconnected);
  }

  Future<void> dispose() async {
    await disconnect();
    await _phaseCtrl.close();
    await _messagesCtrl.close();
    await _errorCtrl.close();
    _http.close();
  }
}
