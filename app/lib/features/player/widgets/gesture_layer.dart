import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_brightness/screen_brightness.dart';

import '../../../core/theme/app_theme.dart';

/// Handles platform-appropriate gestures and drag-and-drop around the video:
/// - **Android:** double-tap left/right = ∓10 s, vertical swipe left/right =
///   brightness/volume with animated HUD, pinch-to-zoom (`1.0x–3.0x`), tap toggles controls.
/// - **Windows:** double-click toggles fullscreen, mouse-wheel adjusts volume,
///   drag-and-drop opens video or external subtitle files.
class PlayerGestureLayer extends StatefulWidget {
  const PlayerGestureLayer({
    super.key,
    required this.child,
    required this.zoomScale,
    required this.volume,
    required this.onTap,
    required this.onDoubleTapSkip,
    required this.onDoubleClickFullscreen,
    required this.onVolumeChanged,
    required this.onZoomChanged,
    required this.onFilesDropped,
  });

  final Widget child;
  final double zoomScale;
  final double volume;
  final VoidCallback onTap;
  final ValueChanged<int> onDoubleTapSkip;
  final VoidCallback onDoubleClickFullscreen;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<double> onZoomChanged;
  final ValueChanged<List<String>> onFilesDropped;

  @override
  State<PlayerGestureLayer> createState() => _PlayerGestureLayerState();
}

class _PlayerGestureLayerState extends State<PlayerGestureLayer> {
  bool _draggingFiles = false;
  String? _hudLabel;
  IconData? _hudIcon;
  double? _hudProgress;
  Timer? _hudTimer;

  // Vertical swipe tracking
  double? _startY;
  double? _startX;
  double _startValue = 0.5;
  bool _isLeftSide = true;
  double _pinchBase = 1.0;

  @override
  void dispose() {
    _hudTimer?.cancel();
    super.dispose();
  }

  void _showHud(IconData icon, String label, {double? progress}) {
    _hudTimer?.cancel();
    setState(() {
      _hudIcon = icon;
      _hudLabel = label;
      _hudProgress = progress;
    });
    _hudTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) {
        setState(() {
          _hudLabel = null;
          _hudProgress = null;
        });
      }
    });
  }

  Future<void> _onVerticalDragStart(
    DragStartDetails details,
    double width,
  ) async {
    _startY = details.localPosition.dy;
    _startX = details.localPosition.dx;
    _isLeftSide = (_startX ?? 0) < width / 2;

    if (_isLeftSide && Platform.isAndroid) {
      try {
        _startValue = await ScreenBrightness.instance.application;
      } on Exception {
        _startValue = 0.5;
      }
    } else {
      _startValue = widget.volume;
    }
  }

  Future<void> _onVerticalDragUpdate(
    DragUpdateDetails details,
    double height,
  ) async {
    if (_startY == null || height <= 0) return;
    final deltaFraction = (_startY! - details.localPosition.dy) / (height * 0.6);

    if (_isLeftSide && Platform.isAndroid) {
      final next = (_startValue + deltaFraction).clamp(0.05, 1.0);
      try {
        await ScreenBrightness.instance.setApplicationScreenBrightness(next);
        _showHud(
          Icons.brightness_6_rounded,
          '${(next * 100).round()}%',
          progress: next,
        );
      } on Exception {
        // Ignore on unsupported devices.
      }
    } else {
      final next = (_startValue + deltaFraction * 100).clamp(0.0, 200.0);
      widget.onVolumeChanged(next);
      _showHud(
        next <= 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
        '${next.round()}%',
        progress: (next / 200.0).clamp(0.0, 1.0),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    Widget content = LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;

        return Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent && Platform.isWindows) {
              final step = event.scrollDelta.dy < 0 ? 5.0 : -5.0;
              final next = (widget.volume + step).clamp(0.0, 200.0);
              widget.onVolumeChanged(next);
              _showHud(
                next <= 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                '${next.round()}%',
                progress: (next / 200.0).clamp(0.0, 1.0),
              );
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onTap,
            onDoubleTapDown: (details) {
              if (Platform.isWindows) {
                widget.onDoubleClickFullscreen();
                return;
              }
              final dx = details.localPosition.dx;
              if (dx < w * 0.4) {
                widget.onDoubleTapSkip(-10);
                _showHud(Icons.replay_10_rounded, '-10 s');
              } else if (dx > w * 0.6) {
                widget.onDoubleTapSkip(10);
                _showHud(Icons.forward_10_rounded, '+10 s');
              } else {
                widget.onDoubleClickFullscreen();
              }
            },
            onVerticalDragStart: Platform.isAndroid
                ? (d) => _onVerticalDragStart(d, w)
                : null,
            onVerticalDragUpdate: Platform.isAndroid
                ? (d) => _onVerticalDragUpdate(d, h)
                : null,
            onScaleStart: Platform.isAndroid
                ? (_) => _pinchBase = widget.zoomScale
                : null,
            onScaleUpdate: Platform.isAndroid
                ? (details) {
                    if ((details.scale - 1.0).abs() > 0.05) {
                      widget.onZoomChanged(
                        (_pinchBase * details.scale).clamp(1.0, 3.0),
                      );
                    }
                  }
                : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Transform.scale(
                  scale: widget.zoomScale,
                  child: widget.child,
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: _hudLabel == null
                      ? const SizedBox.shrink()
                      : Center(
                          key: ValueKey(_hudLabel),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                              child: Container(
                                width: _hudProgress != null ? 170 : null,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xC8121522),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: SwColors.borderStrong,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (_hudIcon != null) ...[
                                          Icon(
                                            _hudIcon,
                                            color: cs.primary,
                                            size: 22,
                                          ),
                                          const SizedBox(width: 8),
                                        ],
                                        Text(
                                          _hudLabel!,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (_hudProgress != null) ...[
                                      const SizedBox(height: 8),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(99),
                                        child: LinearProgressIndicator(
                                          value: _hudProgress,
                                          minHeight: 5,
                                          backgroundColor: Colors.white12,
                                          color: cs.primary,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
                if (_draggingFiles)
                  Container(
                    color: Colors.black.withAlpha(165),
                    alignment: Alignment.center,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 22,
                      ),
                      decoration: BoxDecoration(
                        color: SwColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: cs.primary, width: 2),
                        boxShadow: [
                          BoxShadow(
                            color: cs.primary.withAlpha(80),
                            blurRadius: 28,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.file_upload_outlined,
                            size: 36,
                            color: cs.primary,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Drop video or subtitle file to load',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (Platform.isWindows) {
      content = DropTarget(
        onDragEntered: (_) => setState(() => _draggingFiles = true),
        onDragExited: (_) => setState(() => _draggingFiles = false),
        onDragDone: (details) {
          setState(() => _draggingFiles = false);
          final paths = details.files
              .map((f) => f.path)
              .where((p) => p.isNotEmpty)
              .toList();
          if (paths.isNotEmpty) {
            widget.onFilesDropped(paths);
          }
        },
        child: content,
      );
    }

    return content;
  }
}
