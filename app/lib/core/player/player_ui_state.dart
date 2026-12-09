import 'package:flutter/widgets.dart';

/// Aspect ratio fit options available in the custom player UI.
enum PlayerAspectMode {
  fit('Fit', null),
  fill('Fill', null),
  ratio16x9('16:9', 16 / 9),
  ratio4x3('4:3', 4 / 3),
  original('Original', null);

  const PlayerAspectMode(this.label, this.aspectRatio);

  final String label;
  final double? aspectRatio;

  BoxFit get boxFit => switch (this) {
        PlayerAspectMode.fill => BoxFit.cover,
        _ => BoxFit.contain,
      };
}

/// Subtitle visual styling applied via libmpv properties.
@immutable
class SubtitleStyleConfig {
  const SubtitleStyleConfig({
    this.fontSize = 42,
    this.textColorHex = '#FFFFFFFF',
    this.bgColorHex = '#80000000',
    this.verticalPos = 95,
  });

  /// libmpv `sub-font-size` (roughly pixels on 720p virtual canvas).
  final double fontSize;

  /// libmpv `#AARRGGBB` hex color string.
  final String textColorHex;

  /// libmpv `#AARRGGBB` background box hex color string.
  final String bgColorHex;

  /// libmpv `sub-pos` (0 = top, 100 = bottom).
  final int verticalPos;

  SubtitleStyleConfig copyWith({
    double? fontSize,
    String? textColorHex,
    String? bgColorHex,
    int? verticalPos,
  }) {
    return SubtitleStyleConfig(
      fontSize: fontSize ?? this.fontSize,
      textColorHex: textColorHex ?? this.textColorHex,
      bgColorHex: bgColorHex ?? this.bgColorHex,
      verticalPos: verticalPos ?? this.verticalPos,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SubtitleStyleConfig &&
      other.fontSize == fontSize &&
      other.textColorHex == textColorHex &&
      other.bgColorHex == bgColorHex &&
      other.verticalPos == verticalPos;

  @override
  int get hashCode =>
      Object.hash(fontSize, textColorHex, bgColorHex, verticalPos);
}

/// Snapshot of current media telemetry displayed in the Media Info panel.
@immutable
class MediaInfoSnapshot {
  const MediaInfoSnapshot({
    this.videoCodec = '—',
    this.audioCodec = '—',
    this.resolution = '—',
    this.fps = '—',
    this.bitrate = '—',
    this.hwdec = 'no',
    this.chapters = const [],
  });

  final String videoCodec;
  final String audioCodec;
  final String resolution;
  final String fps;
  final String bitrate;
  final String hwdec;
  final List<ChapterEntry> chapters;
}

/// Single chapter marker reported by libmpv.
@immutable
class ChapterEntry {
  const ChapterEntry({
    required this.index,
    required this.title,
    required this.time,
  });

  final int index;
  final String title;
  final Duration time;
}

/// Local UI preferences/state for the media player (never synced to room).
@immutable
class PlayerUiState {
  const PlayerUiState({
    this.aspectMode = PlayerAspectMode.fit,
    this.subtitleStyle = const SubtitleStyleConfig(),
    this.subDelaySecs = 0.0,
    this.audioDelaySecs = 0.0,
    this.isFullscreen = false,
    this.isLooping = false,
    this.muted = false,
    this.lastNonZeroVolume = 100.0,
    this.zoomScale = 1.0,
  });

  final PlayerAspectMode aspectMode;
  final SubtitleStyleConfig subtitleStyle;
  final double subDelaySecs;
  final double audioDelaySecs;
  final bool isFullscreen;
  final bool isLooping;
  final bool muted;
  final double lastNonZeroVolume;
  final double zoomScale;

  PlayerUiState copyWith({
    PlayerAspectMode? aspectMode,
    SubtitleStyleConfig? subtitleStyle,
    double? subDelaySecs,
    double? audioDelaySecs,
    bool? isFullscreen,
    bool? isLooping,
    bool? muted,
    double? lastNonZeroVolume,
    double? zoomScale,
  }) {
    return PlayerUiState(
      aspectMode: aspectMode ?? this.aspectMode,
      subtitleStyle: subtitleStyle ?? this.subtitleStyle,
      subDelaySecs: subDelaySecs ?? this.subDelaySecs,
      audioDelaySecs: audioDelaySecs ?? this.audioDelaySecs,
      isFullscreen: isFullscreen ?? this.isFullscreen,
      isLooping: isLooping ?? this.isLooping,
      muted: muted ?? this.muted,
      lastNonZeroVolume: lastNonZeroVolume ?? this.lastNonZeroVolume,
      zoomScale: zoomScale ?? this.zoomScale,
    );
  }
}
