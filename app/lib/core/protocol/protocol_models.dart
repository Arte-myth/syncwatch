import 'package:flutter/foundation.dart';

const int protocolVersion = 1;

enum SourceType {
  hostStream,
  localFile,
  url,
  youtube;

  static SourceType? tryParse(String? raw) => switch (raw) {
        'hostStream' => SourceType.hostStream,
        'localFile' => SourceType.localFile,
        'url' => SourceType.url,
        'youtube' => SourceType.youtube,
        _ => null,
      };
}

enum ControlMode {
  everyone,
  hostOnly;

  static ControlMode parse(String? raw) =>
      raw == 'hostOnly' ? ControlMode.hostOnly : ControlMode.everyone;
}

enum FileMatchStatus {
  none,
  matched,
  mismatch,
  unselected;

  static FileMatchStatus parse(String? raw) => switch (raw) {
        'matched' => FileMatchStatus.matched,
        'mismatch' => FileMatchStatus.mismatch,
        'unselected' => FileMatchStatus.unselected,
        _ => FileMatchStatus.none,
      };
}

enum ConnectionQuality {
  good,
  fair,
  poor;

  static ConnectionQuality parse(String? raw) => switch (raw) {
        'fair' => ConnectionQuality.fair,
        'poor' => ConnectionQuality.poor,
        _ => ConnectionQuality.good,
      };
}

@immutable
class PlaybackStateModel {
  const PlaybackStateModel({
    this.seq = 0,
    this.sourceId,
    this.sourceType,
    this.sourceMeta = const {},
    this.playing = false,
    this.positionMs = 0,
    this.rate = 1.0,
    this.serverTimeMs = 0,
    this.systemPausedByMember,
  });

  final int seq;
  final String? sourceId;
  final SourceType? sourceType;
  final Map<String, dynamic> sourceMeta;
  final bool playing;
  final int positionMs;
  final double rate;
  final int serverTimeMs;
  final String? systemPausedByMember;

  factory PlaybackStateModel.fromJson(Map<String, dynamic> json) {
    final rawMeta = json['sourceMeta'];
    return PlaybackStateModel(
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      sourceId: json['sourceId'] as String?,
      sourceType: SourceType.tryParse(json['sourceType'] as String?),
      sourceMeta: rawMeta is Map<String, dynamic>
          ? Map<String, dynamic>.from(rawMeta)
          : const {},
      playing: json['playing'] as bool? ?? false,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      rate: (json['rate'] as num?)?.toDouble() ?? 1.0,
      serverTimeMs: (json['serverTimeMs'] as num?)?.toInt() ?? 0,
      systemPausedByMember: json['systemPausedByMember'] as String?,
    );
  }

  /// Computes expected playback position in ms at [serverNowMs].
  int expectedPositionMs(int serverNowMs) {
    if (!playing) return positionMs;
    final elapsed = (serverNowMs - serverTimeMs).clamp(0, 86400000);
    return (positionMs + elapsed * rate).round().clamp(0, 864000000);
  }
}

@immutable
class MemberInfo {
  const MemberInfo({
    required this.id,
    required this.displayName,
    required this.color,
    required this.role,
    this.connected = true,
    this.muted = false,
    this.speaking = false,
    this.buffering = false,
    this.fileStatus = FileMatchStatus.none,
    this.connectionQuality = ConnectionQuality.good,
    this.driftMs = 0,
  });

  final String id;
  final String displayName;
  final String color;
  final String role; // 'host' | 'participant'
  final bool connected;
  final bool muted;
  final bool speaking;
  final bool buffering;
  final FileMatchStatus fileStatus;
  final ConnectionQuality connectionQuality;
  final int driftMs;

  bool get isHost => role == 'host';

  factory MemberInfo.fromJson(Map<String, dynamic> json) {
    return MemberInfo(
      id: json['id'] as String? ?? '',
      displayName: json['displayName'] as String? ?? 'Guest',
      color: json['color'] as String? ?? '#6C63FF',
      role: json['role'] as String? ?? 'participant',
      connected: json['connected'] as bool? ?? true,
      muted: json['muted'] as bool? ?? false,
      speaking: json['speaking'] as bool? ?? false,
      buffering: json['buffering'] as bool? ?? false,
      fileStatus: FileMatchStatus.parse(json['fileStatus'] as String?),
      connectionQuality:
          ConnectionQuality.parse(json['connectionQuality'] as String?),
      driftMs: (json['driftMs'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class ChatMessageModel {
  const ChatMessageModel({
    required this.id,
    required this.system,
    this.senderId,
    required this.senderName,
    required this.senderColor,
    this.text,
    this.reactionEmoji,
    required this.sentAtMs,
  });

  final String id;
  final bool system;
  final String? senderId;
  final String senderName;
  final String senderColor;
  final String? text;
  final String? reactionEmoji;
  final int sentAtMs;

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    return ChatMessageModel(
      id: json['id'] as String? ?? '',
      system: json['system'] as bool? ?? false,
      senderId: json['senderId'] as String?,
      senderName: json['senderName'] as String? ?? 'System',
      senderColor: json['senderColor'] as String? ?? '#888888',
      text: _unescapeHtml(json['text'] as String?),
      reactionEmoji: json['reactionEmoji'] as String?,
      sentAtMs: (json['sentAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  static String? _unescapeHtml(String? raw) {
    if (raw == null) return null;
    return raw.replaceAll('&lt;', '<').replaceAll('&gt;', '>');
  }
}

@immutable
class RoomLookupResult {
  const RoomLookupResult({
    required this.exists,
    this.code = '',
    this.passwordRequired = false,
    this.memberCount = 0,
    this.maxMembers = 8,
    this.controlMode = ControlMode.everyone,
    this.waitForEveryone = true,
  });

  final bool exists;
  final String code;
  final bool passwordRequired;
  final int memberCount;
  final int maxMembers;
  final ControlMode controlMode;
  final bool waitForEveryone;
}
