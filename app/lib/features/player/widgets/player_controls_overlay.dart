import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/player/player_ui_state.dart';
import 'player_seek_bar.dart';

/// Custom player controls overlay distinguishing **synced** controls (Play/Pause,
/// Seek, ±10 s skip, Speed) from **local-only** controls (Volume, Mute, Tracks,
/// Sub Style/Delay, Aspect Ratio, Loop, Screenshot, Media Info, PiP, Fullscreen).
class PlayerControlsOverlay extends StatelessWidget {
  const PlayerControlsOverlay({
    super.key,
    required this.visible,
    required this.title,
    required this.playing,
    required this.buffering,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.rate,
    required this.volume,
    required this.uiState,
    required this.chapters,
    required this.canControlPlayback,
    required this.onUserInteraction,
    required this.onOpenFile,
    required this.onPlayPause,
    required this.onSeek,
    required this.onSkipSeconds,
    required this.onRateChanged,
    required this.onVolumeChanged,
    required this.onToggleMute,
    required this.onCycleAspect,
    required this.onToggleLoop,
    required this.onScreenshot,
    required this.onOpenTracks,
    required this.onOpenSubStyle,
    required this.onOpenMediaInfo,
    required this.onToggleFullscreen,
    this.onEnterPip,
    this.onToggleChat,
    this.onResetZoom,
    this.isRoomMode = false,
    this.unreadChatCount = 0,
  });

  final bool visible;
  final String title;
  final bool playing;
  final bool buffering;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final double rate;
  final double volume;
  final PlayerUiState uiState;
  final List<ChapterEntry> chapters;
  final bool canControlPlayback;
  final VoidCallback onUserInteraction;
  final VoidCallback? onOpenFile;
  final VoidCallback onPlayPause;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<int> onSkipSeconds;
  final ValueChanged<double> onRateChanged;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;
  final VoidCallback onCycleAspect;
  final VoidCallback onToggleLoop;
  final VoidCallback onScreenshot;
  final VoidCallback onOpenTracks;
  final VoidCallback onOpenSubStyle;
  final VoidCallback onOpenMediaInfo;
  final VoidCallback onToggleFullscreen;
  final VoidCallback? onEnterPip;
  final VoidCallback? onToggleChat;
  final VoidCallback? onResetZoom;
  final bool isRoomMode;
  final int unreadChatCount;

  static const List<double> supportedRates = [
    0.25,
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    2.0,
    3.0,
    4.0,
  ];

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 180),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xCC000000),
                Color(0x00000000),
                Color(0x00000000),
                Color(0xDD000000),
              ],
              stops: [0.0, 0.25, 0.65, 1.0],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                // ── Top bar (local utility actions + title) ──────────────────
                _TopBar(
                  title: title,
                  uiState: uiState,
                  onOpenFile: onOpenFile,
                  onOpenMediaInfo: onOpenMediaInfo,
                  onEnterPip: onEnterPip,
                  onToggleChat: onToggleChat,
                  onResetZoom: onResetZoom,
                  unreadChatCount: unreadChatCount,
                  onInteraction: onUserInteraction,
                ),
                const Spacer(),
                // ── Center transport row (synced controls highlighted) ───────
                if (!buffering)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _SyncedActionButton(
                        icon: Icons.replay_10,
                        tooltip: 'Skip -10 s (synced)',
                        enabled: canControlPlayback,
                        accent: primary,
                        onPressed: () {
                          onUserInteraction();
                          onSkipSeconds(-10);
                        },
                      ),
                      const SizedBox(width: 24),
                      _SyncedActionButton(
                        icon: playing
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_filled,
                        iconSize: 56,
                        tooltip: playing ? 'Pause (synced)' : 'Play (synced)',
                        enabled: canControlPlayback,
                        accent: primary,
                        onPressed: () {
                          onUserInteraction();
                          onPlayPause();
                        },
                      ),
                      const SizedBox(width: 24),
                      _SyncedActionButton(
                        icon: Icons.forward_10,
                        tooltip: 'Skip +10 s (synced)',
                        enabled: canControlPlayback,
                        accent: primary,
                        onPressed: () {
                          onUserInteraction();
                          onSkipSeconds(10);
                        },
                      ),
                    ],
                  ),
                const Spacer(),
                // ── Bottom seek bar + control rows ───────────────────────────
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: PlayerSeekBar(
                    position: position,
                    duration: duration,
                    buffered: buffered,
                    chapters: chapters,
                    isSynced: isRoomMode,
                    onScrubStart: onUserInteraction,
                    onScrubUpdate: (_) => onUserInteraction(),
                    onSeek: (target) {
                      if (!canControlPlayback) return;
                      onUserInteraction();
                      onSeek(target);
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                  child: _BottomControlsRow(
                    playing: playing,
                    rate: rate,
                    volume: volume,
                    uiState: uiState,
                    canControlPlayback: canControlPlayback,
                    primary: primary,
                    onUserInteraction: onUserInteraction,
                    onPlayPause: onPlayPause,
                    onRateChanged: onRateChanged,
                    onVolumeChanged: onVolumeChanged,
                    onToggleMute: onToggleMute,
                    onCycleAspect: onCycleAspect,
                    onToggleLoop: onToggleLoop,
                    onScreenshot: onScreenshot,
                    onOpenTracks: onOpenTracks,
                    onOpenSubStyle: onOpenSubStyle,
                    onToggleFullscreen: onToggleFullscreen,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.uiState,
    required this.onOpenFile,
    required this.onOpenMediaInfo,
    required this.onEnterPip,
    required this.onToggleChat,
    required this.onResetZoom,
    required this.unreadChatCount,
    required this.onInteraction,
  });

  final String title;
  final PlayerUiState uiState;
  final VoidCallback? onOpenFile;
  final VoidCallback onOpenMediaInfo;
  final VoidCallback? onEnterPip;
  final VoidCallback? onToggleChat;
  final VoidCallback? onResetZoom;
  final int unreadChatCount;
  final VoidCallback onInteraction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          if (onOpenFile != null)
            IconButton(
              icon: const Icon(Icons.folder_open, color: Colors.white),
              tooltip: 'Open local file (local)',
              onPressed: () {
                onInteraction();
                onOpenFile!();
              },
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (uiState.zoomScale > 1.01 && onResetZoom != null)
            TextButton.icon(
              onPressed: () {
                onInteraction();
                onResetZoom!();
              },
              icon: const Icon(Icons.zoom_out_map, size: 18),
              label: Text('${uiState.zoomScale.toStringAsFixed(1)}x'),
            ),
          if (Platform.isAndroid && onEnterPip != null)
            IconButton(
              icon: const Icon(Icons.picture_in_picture_alt, color: Colors.white),
              tooltip: 'Picture-in-Picture (local)',
              onPressed: () {
                onInteraction();
                onEnterPip!();
              },
            ),
          if (onToggleChat != null)
            IconButton(
              icon: Badge(
                isLabelVisible: unreadChatCount > 0,
                label: Text('$unreadChatCount'),
                child: const Icon(Icons.chat_bubble_outline, color: Colors.white),
              ),
              tooltip: 'Toggle chat (C)',
              onPressed: () {
                onInteraction();
                onToggleChat!();
              },
            ),
          IconButton(
            icon: const Icon(Icons.info_outline, color: Colors.white),
            tooltip: 'Media info & chapters (local)',
            onPressed: () {
              onInteraction();
              onOpenMediaInfo();
            },
          ),
        ],
      ),
    );
  }
}

class _BottomControlsRow extends StatelessWidget {
  const _BottomControlsRow({
    required this.playing,
    required this.rate,
    required this.volume,
    required this.uiState,
    required this.canControlPlayback,
    required this.primary,
    required this.onUserInteraction,
    required this.onPlayPause,
    required this.onRateChanged,
    required this.onVolumeChanged,
    required this.onToggleMute,
    required this.onCycleAspect,
    required this.onToggleLoop,
    required this.onScreenshot,
    required this.onOpenTracks,
    required this.onOpenSubStyle,
    required this.onToggleFullscreen,
  });

  final bool playing;
  final double rate;
  final double volume;
  final PlayerUiState uiState;
  final bool canControlPlayback;
  final Color primary;
  final VoidCallback onUserInteraction;
  final VoidCallback onPlayPause;
  final ValueChanged<double> onRateChanged;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;
  final VoidCallback onCycleAspect;
  final VoidCallback onToggleLoop;
  final VoidCallback onScreenshot;
  final VoidCallback onOpenTracks;
  final VoidCallback onOpenSubStyle;
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;

    return Row(
      children: [
        // Synced Play/Pause
        IconButton(
          icon: Icon(
            playing ? Icons.pause : Icons.play_arrow,
            color: canControlPlayback ? primary : Colors.white38,
          ),
          tooltip: playing ? 'Pause (Space, synced)' : 'Play (Space, synced)',
          onPressed: canControlPlayback
              ? () {
                  onUserInteraction();
                  onPlayPause();
                }
              : null,
        ),
        // Local volume & mute (0–200 %)
        IconButton(
          icon: Icon(
            uiState.muted || volume <= 0
                ? Icons.volume_off
                : volume > 100
                    ? Icons.volume_up
                    : Icons.volume_down,
            color: Colors.white,
          ),
          tooltip: 'Mute (M, local)',
          onPressed: () {
            onUserInteraction();
            onToggleMute();
          },
        ),
        if (isWide)
          SizedBox(
            width: 110,
            child: Slider(
              value: (uiState.muted ? 0.0 : volume).clamp(0.0, 200.0),
              min: 0,
              max: 200,
              divisions: 40,
              label: '${(uiState.muted ? 0 : volume).round()}%',
              activeColor: volume > 100 ? Colors.amberAccent : Colors.white,
              onChanged: (v) {
                onUserInteraction();
                onVolumeChanged(v);
              },
            ),
          ),
        const Spacer(),
        // Synced Speed selector
        PopupMenuButton<double>(
          tooltip: 'Playback speed (synced)',
          enabled: canControlPlayback,
          color: const Color(0xFF1E1E1E),
          onSelected: (r) {
            onUserInteraction();
            onRateChanged(r);
          },
          itemBuilder: (_) => PlayerControlsOverlay.supportedRates
              .map(
                (r) => PopupMenuItem<double>(
                  value: r,
                  child: Text(
                    '${r}x',
                    style: TextStyle(
                      color: (r - rate).abs() < 0.01 ? primary : Colors.white,
                      fontWeight: (r - rate).abs() < 0.01
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                ),
              )
              .toList(),
          child: Container(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '${rate.toStringAsFixed(rate == rate.roundToDouble() ? 0 : 2)}x',
              style: TextStyle(
                color: canControlPlayback ? primary : Colors.white38,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ),
        // Local-only Audio/Subtitle Tracks
        IconButton(
          icon: const Icon(Icons.subtitles_outlined, color: Colors.white),
          tooltip: 'Audio & Subtitles (local)',
          onPressed: () {
            onUserInteraction();
            onOpenTracks();
          },
        ),
        // Local-only Subtitle style & A/V delay
        IconButton(
          icon: const Icon(Icons.tune, color: Colors.white),
          tooltip: 'Subtitle style & A/V delay (local)',
          onPressed: () {
            onUserInteraction();
            onOpenSubStyle();
          },
        ),
        // Local-only Aspect ratio
        TextButton(
          onPressed: () {
            onUserInteraction();
            onCycleAspect();
          },
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: Colors.white,
          ),
          child: Text(
            uiState.aspectMode.label,
            style: const TextStyle(fontSize: 12),
          ),
        ),
        if (isWide) ...[
          IconButton(
            icon: Icon(
              uiState.isLooping ? Icons.repeat_one : Icons.repeat,
              color: uiState.isLooping ? Colors.amberAccent : Colors.white70,
            ),
            tooltip: 'Loop (local)',
            onPressed: () {
              onUserInteraction();
              onToggleLoop();
            },
          ),
          IconButton(
            icon: const Icon(Icons.camera_alt_outlined, color: Colors.white),
            tooltip: 'Screenshot (local)',
            onPressed: () {
              onUserInteraction();
              onScreenshot();
            },
          ),
        ],
        // Local-only Fullscreen
        IconButton(
          icon: Icon(
            uiState.isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
            color: Colors.white,
          ),
          tooltip: 'Fullscreen (F, local)',
          onPressed: () {
            onUserInteraction();
            onToggleFullscreen();
          },
        ),
      ],
    );
  }
}

class _SyncedActionButton extends StatelessWidget {
  const _SyncedActionButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.accent,
    required this.onPressed,
    this.iconSize = 34,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final Color accent;
  final VoidCallback onPressed;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon),
      iconSize: iconSize,
      color: enabled ? Colors.white : Colors.white38,
      style: IconButton.styleFrom(
        minimumSize: const Size(52, 52),
        backgroundColor: Colors.black45,
        side: BorderSide(
          color: enabled ? accent.withAlpha(160) : Colors.white24,
        ),
      ),
      tooltip: tooltip,
      onPressed: enabled ? onPressed : null,
    );
  }
}
