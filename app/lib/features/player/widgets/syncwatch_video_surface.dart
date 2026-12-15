import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/player/player_controller.dart';
import '../../../core/player/player_ui_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/sw_widgets.dart';
import 'gesture_layer.dart';
import 'player_controls_overlay.dart';
import 'player_sheets.dart';

/// Reusable custom video player surface combining libmpv video output,
/// gesture/drag-drop handling, auto-hiding controls, buffering/error states,
/// empty state guidance, and modal sheets for tracks, subtitle styling, and media info.
class SyncWatchVideoSurface extends StatefulWidget {
  const SyncWatchVideoSurface({
    super.key,
    required this.controller,
    required this.title,
    required this.uiState,
    required this.onUiStateChanged,
    required this.onToggleFullscreen,
    this.onOpenFile,
    this.onFilesDropped,
    this.onSyncPlayPause,
    this.onSyncSeek,
    this.onSyncSkipSeconds,
    this.onSyncRate,
    this.onEnterPip,
    this.onToggleChat,
    this.canControlPlayback = true,
    this.isRoomMode = false,
    this.unreadChatCount = 0,
    this.errorMessage,
    this.bannerWidget,
    this.emptyStateWidget,
    this.floatingOverlayWidget,
  });

  final PlayerController controller;
  final String title;
  final PlayerUiState uiState;
  final ValueChanged<PlayerUiState> onUiStateChanged;
  final VoidCallback onToggleFullscreen;
  final VoidCallback? onOpenFile;
  final ValueChanged<List<String>>? onFilesDropped;
  final VoidCallback? onSyncPlayPause;
  final ValueChanged<Duration>? onSyncSeek;
  final ValueChanged<int>? onSyncSkipSeconds;
  final ValueChanged<double>? onSyncRate;
  final VoidCallback? onEnterPip;
  final VoidCallback? onToggleChat;
  final bool canControlPlayback;
  final bool isRoomMode;
  final int unreadChatCount;
  final String? errorMessage;
  final Widget? bannerWidget;
  final Widget? emptyStateWidget;
  final Widget? floatingOverlayWidget;

  @override
  State<SyncWatchVideoSurface> createState() => SyncWatchVideoSurfaceState();
}

class SyncWatchVideoSurfaceState extends State<SyncWatchVideoSurface> {
  bool _controlsVisible = true;
  Timer? _hideTimer;
  List<ChapterEntry> _chapters = const [];
  String? _mpvError;
  bool _externalErrorDismissed = false;
  StreamSubscription<String>? _errSub;

  @override
  void initState() {
    super.initState();
    _restartHideTimer();
    _errSub = widget.controller.errorStream.listen((err) {
      if (err.trim().isNotEmpty && mounted) {
        setState(() => _mpvError = err);
      }
    });
  }

  @override
  void didUpdateWidget(SyncWatchVideoSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.errorMessage != oldWidget.errorMessage) {
      _externalErrorDismissed = false;
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _errSub?.cancel();
    super.dispose();
  }

  void showControlsAndRestartTimer() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _restartHideTimer();
  }

  void _toggleControls() {
    if (_controlsVisible) {
      _hideTimer?.cancel();
      setState(() => _controlsVisible = false);
    } else {
      showControlsAndRestartTimer();
    }
  }

  void _restartHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && widget.controller.playing) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _handlePlayPause() {
    if (widget.onSyncPlayPause != null) {
      widget.onSyncPlayPause!();
    } else {
      widget.controller.playOrPause();
    }
  }

  void _handleSeek(Duration target) {
    final clamped = target < Duration.zero ? Duration.zero : target;
    if (widget.onSyncSeek != null) {
      widget.onSyncSeek!(clamped);
    } else {
      widget.controller.seek(clamped);
    }
  }

  void _handleSkip(int deltaSecs) {
    if (widget.onSyncSkipSeconds != null) {
      widget.onSyncSkipSeconds!(deltaSecs);
      return;
    }
    final target = widget.controller.position + Duration(seconds: deltaSecs);
    _handleSeek(target);
  }

  void _handleRate(double rate) {
    if (widget.onSyncRate != null) {
      widget.onSyncRate!(rate);
    } else {
      widget.controller.setRate(rate);
    }
  }

  void _handleVolume(double vol) {
    final clamped = vol.clamp(0.0, 200.0);
    widget.controller.setVolume(clamped);
    widget.onUiStateChanged(
      widget.uiState.copyWith(
        muted: clamped <= 0,
        lastNonZeroVolume:
            clamped > 0 ? clamped : widget.uiState.lastNonZeroVolume,
      ),
    );
  }

  void _handleToggleMute() {
    if (widget.uiState.muted || widget.controller.volume <= 0) {
      final restore = widget.uiState.lastNonZeroVolume > 0
          ? widget.uiState.lastNonZeroVolume
          : 100.0;
      widget.controller.setVolume(restore);
      widget.onUiStateChanged(widget.uiState.copyWith(muted: false));
    } else {
      final current = widget.controller.volume;
      widget.controller.setVolume(0.0);
      widget.onUiStateChanged(
        widget.uiState.copyWith(
          muted: true,
          lastNonZeroVolume: current > 0 ? current : 100.0,
        ),
      );
    }
  }

  void _cycleAspect() {
    const values = PlayerAspectMode.values;
    final nextIdx = (widget.uiState.aspectMode.index + 1) % values.length;
    widget.onUiStateChanged(
      widget.uiState.copyWith(aspectMode: values[nextIdx]),
    );
  }

  Future<void> _toggleLoop() async {
    final next = !widget.uiState.isLooping;
    await widget.controller.setPlaylistMode(
      next ? PlaylistMode.single : PlaylistMode.none,
    );
    widget.onUiStateChanged(widget.uiState.copyWith(isLooping: next));
  }

  Future<void> _captureScreenshot() async {
    final bytes = await widget.controller.screenshot();
    if (!mounted) return;
    if (bytes == null || bytes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not capture screenshot yet.')),
      );
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final file =
          File('${dir.path}${Platform.pathSeparator}syncwatch_$ts.png');
      await file.writeAsBytes(bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Screenshot saved: ${file.path}')),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Screenshot error: $e')),
      );
    }
  }

  Future<void> _pickExternalSubtitle() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['srt', 'ass', 'ssa', 'vtt', 'sub'],
      dialogTitle: 'Select subtitle file',
    );
    final path = picked?.path;
    if (path != null) {
      await widget.controller.loadExternalSubtitle(path, title: picked?.name);
    }
  }

  Future<void> _openMediaInfo() async {
    final info = await widget.controller.getMediaInfo();
    if (!mounted) return;
    setState(() => _chapters = info.chapters);
    await showMediaInfoSheet(
      context: context,
      info: info,
      onJumpToChapter: (t) {
        if (widget.canControlPlayback) _handleSeek(t);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final externalErr =
        _externalErrorDismissed ? null : widget.errorMessage;
    final displayedError = externalErr ?? _mpvError;
    final cs = Theme.of(context).colorScheme;

    return MouseRegion(
      onHover: (_) => showControlsAndRestartTimer(),
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // ── Video output with local aspect ratio + gestures ──────────
            StreamBuilder<double>(
              stream: widget.controller.volumeStream,
              initialData: widget.controller.volume,
              builder: (context, volSnap) {
                final volume = volSnap.data ?? widget.controller.volume;
                return PlayerGestureLayer(
                  zoomScale: widget.uiState.zoomScale,
                  volume: volume,
                  onTap: _toggleControls,
                  onDoubleTapSkip: (s) {
                    if (widget.canControlPlayback) _handleSkip(s);
                  },
                  onDoubleClickFullscreen: widget.onToggleFullscreen,
                  onVolumeChanged: _handleVolume,
                  onZoomChanged: (z) => widget.onUiStateChanged(
                    widget.uiState.copyWith(zoomScale: z),
                  ),
                  onFilesDropped: (paths) {
                    if (widget.onFilesDropped != null) {
                      widget.onFilesDropped!(paths);
                    }
                  },
                  child: Center(
                    child: Video(
                      controller: widget.controller.videoController,
                      fit: widget.uiState.aspectMode.boxFit,
                      aspectRatio: widget.uiState.aspectMode.aspectRatio,
                      controls: null,
                    ),
                  ),
                );
              },
            ),

            // ── Optional Empty Stage Guidance ─────────────────────────────
            if (widget.emptyStateWidget != null)
              StreamBuilder<Duration>(
                stream: widget.controller.durationStream,
                initialData: widget.controller.duration,
                builder: (context, durSnap) {
                  final dur = durSnap.data ?? Duration.zero;
                  if (dur > Duration.zero) return const SizedBox.shrink();
                  return widget.emptyStateWidget!;
                },
              ),

            // ── Buffering pill ────────────────────────────────────────────
            StreamBuilder<bool>(
              stream: widget.controller.bufferingStream,
              initialData: widget.controller.buffering,
              builder: (context, snap) {
                if (snap.data != true) return const SizedBox.shrink();
                return Center(
                  child: SwGlassPill(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    borderColor: cs.primary.withAlpha(110),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'Buffering...',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            // ── Custom Controls Overlay ───────────────────────────────────
            StreamBuilder<bool>(
              stream: widget.controller.playingStream,
              initialData: widget.controller.playing,
              builder: (context, playSnap) {
                return StreamBuilder<Duration>(
                  stream: widget.controller.positionStream,
                  initialData: widget.controller.position,
                  builder: (context, posSnap) {
                    return StreamBuilder<Duration>(
                      stream: widget.controller.durationStream,
                      initialData: widget.controller.duration,
                      builder: (context, durSnap) {
                        return StreamBuilder<Duration>(
                          stream: widget.controller.bufferStream,
                          initialData: widget.controller.buffer,
                          builder: (context, bufSnap) {
                            return StreamBuilder<double>(
                              stream: widget.controller.rateStream,
                              initialData: widget.controller.rate,
                              builder: (context, rateSnap) {
                                return StreamBuilder<double>(
                                  stream: widget.controller.volumeStream,
                                  initialData: widget.controller.volume,
                                  builder: (context, volSnap) {
                                    return PlayerControlsOverlay(
                                      visible: _controlsVisible,
                                      title: widget.title,
                                      playing: playSnap.data ?? false,
                                      buffering: widget.controller.buffering,
                                      position: posSnap.data ?? Duration.zero,
                                      duration: durSnap.data ?? Duration.zero,
                                      buffered: bufSnap.data ?? Duration.zero,
                                      rate: rateSnap.data ?? 1.0,
                                      volume: volSnap.data ?? 100.0,
                                      uiState: widget.uiState,
                                      chapters: _chapters,
                                      canControlPlayback:
                                          widget.canControlPlayback,
                                      isRoomMode: widget.isRoomMode,
                                      unreadChatCount: widget.unreadChatCount,
                                      onUserInteraction:
                                          showControlsAndRestartTimer,
                                      onOpenFile: widget.onOpenFile,
                                      onPlayPause: _handlePlayPause,
                                      onSeek: _handleSeek,
                                      onSkipSeconds: _handleSkip,
                                      onRateChanged: _handleRate,
                                      onVolumeChanged: _handleVolume,
                                      onToggleMute: _handleToggleMute,
                                      onCycleAspect: _cycleAspect,
                                      onToggleLoop: _toggleLoop,
                                      onScreenshot: _captureScreenshot,
                                      onOpenTracks: () => showTracksSheet(
                                        context: context,
                                        tracks: widget.controller.tracks,
                                        current: widget.controller.track,
                                        onSelectAudio:
                                            widget.controller.setAudioTrack,
                                        onSelectSubtitle:
                                            widget.controller.setSubtitleTrack,
                                        onPickExternalSubtitle:
                                            _pickExternalSubtitle,
                                      ),
                                      onOpenSubStyle: () =>
                                          showSubtitleStyleAndDelaySheet(
                                        context: context,
                                        initialStyle:
                                            widget.uiState.subtitleStyle,
                                        initialSubDelay:
                                            widget.uiState.subDelaySecs,
                                        initialAudioDelay:
                                            widget.uiState.audioDelaySecs,
                                        onStyleChanged: (s) {
                                          widget.controller
                                              .applySubtitleStyle(s);
                                          widget.onUiStateChanged(
                                            widget.uiState
                                                .copyWith(subtitleStyle: s),
                                          );
                                        },
                                        onSubDelayChanged: (d) {
                                          widget.controller.setSubtitleDelay(d);
                                          widget.onUiStateChanged(
                                            widget.uiState
                                                .copyWith(subDelaySecs: d),
                                          );
                                        },
                                        onAudioDelayChanged: (d) {
                                          widget.controller.setAudioDelay(d);
                                          widget.onUiStateChanged(
                                            widget.uiState
                                                .copyWith(audioDelaySecs: d),
                                          );
                                        },
                                      ),
                                      onOpenMediaInfo: _openMediaInfo,
                                      onToggleFullscreen:
                                          widget.onToggleFullscreen,
                                      onEnterPip: widget.onEnterPip,
                                      onToggleChat: widget.onToggleChat,
                                      onResetZoom: () =>
                                          widget.onUiStateChanged(
                                        widget.uiState.copyWith(zoomScale: 1.0),
                                      ),
                                    );
                                  },
                                );
                              },
                            );
                          },
                        );
                      },
                    );
                  },
                );
              },
            ),

            // ── Optional banner (e.g. wait-for-everyone or resume prompt) ─
            if (widget.bannerWidget != null)
              Positioned(
                top: 56,
                left: 16,
                right: 16,
                child: widget.bannerWidget!,
              ),

            // ── Error banner (clear of center play/pause controls) ────────
            if (displayedError != null)
              Positioned(
                top: 56,
                left: 16,
                right: 16,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: Material(
                      color: const Color(0xEB3B1019),
                      borderRadius: BorderRadius.circular(14),
                      elevation: 6,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: SwColors.danger.withAlpha(140),
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: SwColors.danger,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                displayedError,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => setState(() {
                                _mpvError = null;
                                _externalErrorDismissed = true;
                              }),
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('Dismiss'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // ── Optional fullscreen floating chat & reaction overlay ──────
            if (widget.floatingOverlayWidget != null)
              widget.floatingOverlayWidget!,
          ],
        ),
      ),
    );
  }
}
