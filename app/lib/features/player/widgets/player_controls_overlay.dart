import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/player/player_ui_state.dart';
import '../../../core/theme/app_theme.dart';
import 'player_seek_bar.dart';

/// Minimalist cinema player overlay with clean top title bar, subtle paused
/// indicator, and a structured bottom control bar distinguishing synced
/// actions from local-only device controls.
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
    this.onLeaveRoom,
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
  final VoidCallback? onLeaveRoom;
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
    final cs = Theme.of(context).colorScheme;

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xC8000000),
                Color(0x00000000),
                Color(0x00000000),
                Color(0xE0000000),
              ],
              stops: [0.0, 0.24, 0.62, 1.0],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                // ── Top bar ─────────────────────────────────────────────────
                AnimatedSlide(
                  offset: visible ? Offset.zero : const Offset(0, -0.12),
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: _TopBar(
                    title: title,
                    uiState: uiState,
                    onOpenFile: onOpenFile,
                    onOpenMediaInfo: onOpenMediaInfo,
                    onEnterPip: onEnterPip,
                    onToggleChat: onToggleChat,
                    onResetZoom: onResetZoom,
                    onLeaveRoom: onLeaveRoom,
                    isRoomMode: isRoomMode,
                    unreadChatCount: unreadChatCount,
                    onInteraction: onUserInteraction,
                  ),
                ),
                const Spacer(),
                // ── Subtle center pause cue (unobtrusive, no button stack) ──
                if (!buffering && !playing && canControlPlayback)
                  GestureDetector(
                    onTap: () {
                      onUserInteraction();
                      onPlayPause();
                    },
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withAlpha(155),
                        border: Border.all(color: Colors.white30),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        size: 38,
                        color: Colors.white,
                      ),
                    ),
                  ),
                if (!canControlPlayback && !buffering)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(155),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: SwColors.borderStrong),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 13,
                          color: SwColors.warning,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Host controls playback',
                          style: TextStyle(
                            color: SwColors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                const Spacer(),
                // ── Bottom seek bar + studio control bar ────────────────────
                AnimatedSlide(
                  offset: visible ? Offset.zero : const Offset(0, 0.12),
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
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
                          primary: cs.primary,
                          onUserInteraction: onUserInteraction,
                          onPlayPause: onPlayPause,
                          onSkipSeconds: onSkipSeconds,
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
    this.onLeaveRoom,
    required this.isRoomMode,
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
  final VoidCallback? onLeaveRoom;
  final bool isRoomMode;
  final int unreadChatCount;
  final VoidCallback onInteraction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          if (onOpenFile != null)
            IconButton(
              icon: const Icon(Icons.folder_open_rounded, color: Colors.white),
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
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                ),
              ),
            ),
          ),
          if (uiState.zoomScale > 1.01 && onResetZoom != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ActionChip(
                avatar: const Icon(Icons.zoom_out_map, size: 15),
                label: Text('${uiState.zoomScale.toStringAsFixed(1)}x'),
                onPressed: () {
                  onInteraction();
                  onResetZoom!();
                },
              ),
            ),
          if (Platform.isAndroid && onEnterPip != null)
            IconButton(
              icon: const Icon(
                Icons.picture_in_picture_alt_rounded,
                color: Colors.white,
              ),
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
                child: const Icon(
                  Icons.chat_bubble_outline_rounded,
                  color: Colors.white,
                ),
              ),
              tooltip: 'Toggle chat (C)',
              onPressed: () {
                onInteraction();
                onToggleChat!();
              },
            ),
          IconButton(
            icon: const Icon(Icons.info_outline_rounded, color: Colors.white),
            tooltip: 'Media info & chapters (local)',
            onPressed: () {
              onInteraction();
              onOpenMediaInfo();
            },
          ),
          if (onLeaveRoom != null)
            IconButton(
              icon: const Icon(Icons.logout_rounded, color: SwColors.danger),
              tooltip: isRoomMode ? 'Leave room' : 'Leave player',
              onPressed: () {
                onInteraction();
                onLeaveRoom!();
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
    required this.onSkipSeconds,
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
  final ValueChanged<int> onSkipSeconds;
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
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            color: canControlPlayback ? primary : Colors.white38,
            size: 26,
          ),
          tooltip: playing ? 'Pause (synced)' : 'Play (synced)',
          onPressed: canControlPlayback
              ? () {
                  onUserInteraction();
                  onPlayPause();
                }
              : null,
        ),
        // Synced -10s / +10s
        IconButton(
          icon: Icon(
            Icons.replay_10_rounded,
            color: canControlPlayback ? Colors.white : Colors.white38,
            size: 22,
          ),
          tooltip: 'Skip -10 s (synced)',
          onPressed: canControlPlayback
              ? () {
                  onUserInteraction();
                  onSkipSeconds(-10);
                }
              : null,
        ),
        IconButton(
          icon: Icon(
            Icons.forward_10_rounded,
            color: canControlPlayback ? Colors.white : Colors.white38,
            size: 22,
          ),
          tooltip: 'Skip +10 s (synced)',
          onPressed: canControlPlayback
              ? () {
                  onUserInteraction();
                  onSkipSeconds(10);
                }
              : null,
        ),
        // Local volume & mute (0–200 %)
        IconButton(
          icon: Icon(
            uiState.muted || volume <= 0
                ? Icons.volume_off_rounded
                : volume > 100
                    ? Icons.volume_up_rounded
                    : Icons.volume_down_rounded,
            color: Colors.white,
          ),
          tooltip: 'Mute (M, local)',
          onPressed: () {
            onUserInteraction();
            onToggleMute();
          },
        ),
        if (isWide) ...[
          SizedBox(
            width: 100,
            child: Slider(
              value: (uiState.muted ? 0.0 : volume).clamp(0.0, 200.0),
              min: 0,
              max: 200,
              divisions: 40,
              label: '${(uiState.muted ? 0 : volume).round()}%',
              activeColor: volume > 100 ? SwColors.warning : Colors.white,
              onChanged: (v) {
                onUserInteraction();
                onVolumeChanged(v);
              },
            ),
          ),
          if (!uiState.muted && volume > 102)
            Text(
              '${volume.round()}%',
              style: const TextStyle(
                fontSize: 11,
                color: SwColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
        const Spacer(),
        // Synced Speed selector
        PopupMenuButton<double>(
          tooltip: 'Playback speed (synced)',
          enabled: canControlPlayback,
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
            constraints: const BoxConstraints(minWidth: 44, minHeight: 36),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(16),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: canControlPlayback ? SwColors.borderStrong : Colors.white12,
              ),
            ),
            child: Text(
              '${rate.toStringAsFixed(rate == rate.roundToDouble() ? 0 : 2)}x',
              style: TextStyle(
                color: canControlPlayback ? Colors.white : Colors.white38,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.subtitles_outlined, color: Colors.white),
          tooltip: 'Audio & Subtitles (local)',
          onPressed: () {
            onUserInteraction();
            onOpenTracks();
          },
        ),
        IconButton(
          icon: const Icon(Icons.tune_rounded, color: Colors.white),
          tooltip: 'Subtitle style & A/V delay (local)',
          onPressed: () {
            onUserInteraction();
            onOpenSubStyle();
          },
        ),
        TextButton(
          onPressed: () {
            onUserInteraction();
            onCycleAspect();
          },
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            foregroundColor: Colors.white,
          ),
          child: Text(
            uiState.aspectMode.label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        if (isWide) ...[
          IconButton(
            icon: Icon(
              uiState.isLooping ? Icons.repeat_one_rounded : Icons.repeat_rounded,
              color: uiState.isLooping ? SwColors.warning : Colors.white70,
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
        IconButton(
          icon: Icon(
            uiState.isFullscreen
                ? Icons.fullscreen_exit_rounded
                : Icons.fullscreen_rounded,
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
