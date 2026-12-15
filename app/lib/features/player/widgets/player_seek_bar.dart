import 'package:material_ui/material_ui.dart';

import '../../../core/player/player_ui_state.dart';
import '../../../core/theme/app_theme.dart';

/// Formats a [Duration] as `MM:SS` or `H:MM:SS`.
String formatMediaDuration(Duration d) {
  final clamped = d.isNegative ? Duration.zero : d;
  final hours = clamped.inHours;
  final mins = clamped.inMinutes.remainder(60).toString().padLeft(2, '0');
  final secs = clamped.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mins:$secs' : '$mins:$secs';
}

/// Sleek cinema seek bar with hover timestamp preview, chapter markers,
/// buffered track, and neutral dark tooltip pill.
class PlayerSeekBar extends StatefulWidget {
  const PlayerSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.onSeek,
    this.onScrubStart,
    this.onScrubUpdate,
    this.onScrubEnd,
    this.chapters = const [],
    this.isSynced = true,
  });

  final Duration position;
  final Duration duration;
  final Duration buffered;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onScrubStart;
  final ValueChanged<Duration>? onScrubUpdate;
  final ValueChanged<Duration>? onScrubEnd;
  final List<ChapterEntry> chapters;
  final bool isSynced;

  @override
  State<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<PlayerSeekBar> {
  double? _dragFraction;
  double? _hoverFraction;

  double get _effectiveFraction {
    if (_dragFraction != null) return _dragFraction!;
    final totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (widget.position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  double get _bufferedFraction {
    final totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (widget.buffered.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  Duration _fractionToDuration(double f) {
    final totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0) return Duration.zero;
    return Duration(milliseconds: (totalMs * f.clamp(0.0, 1.0)).round());
  }

  void _updateFromLocalDx(double dx, double width) {
    if (width <= 0) return;
    final f = (dx / width).clamp(0.0, 1.0);
    setState(() => _dragFraction = f);
    widget.onScrubUpdate?.call(_fractionToDuration(f));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = widget.isSynced ? cs.primary : Colors.white;
    final displayPos = _dragFraction != null
        ? _fractionToDuration(_dragFraction!)
        : widget.position;
    final previewFraction = _dragFraction ?? _hoverFraction;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 30,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final activeHover = previewFraction != null && width > 40;
              final tooltipX = activeHover
                  ? (previewFraction * width - 34)
                      .clamp(0.0, (width - 68).clamp(0.0, width))
                  : 0.0;

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (activeHover)
                    Positioned(
                      left: tooltipX,
                      top: -28,
                      child: IgnorePointer(
                        child: Container(
                          width: 68,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: SwColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: SwColors.borderStrong),
                          ),
                          child: Text(
                            formatMediaDuration(
                              _fractionToDuration(previewFraction),
                            ),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ),
                  MouseRegion(
                    onHover: (e) {
                      if (width > 0) {
                        setState(
                          () => _hoverFraction =
                              (e.localPosition.dx / width).clamp(0.0, 1.0),
                        );
                      }
                    },
                    onExit: (_) => setState(() => _hoverFraction = null),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (details) {
                        widget.onScrubStart?.call();
                        _updateFromLocalDx(details.localPosition.dx, width);
                      },
                      onHorizontalDragUpdate: (details) {
                        _updateFromLocalDx(details.localPosition.dx, width);
                      },
                      onHorizontalDragEnd: (_) {
                        final f = _dragFraction;
                        setState(() => _dragFraction = null);
                        if (f != null) {
                          final target = _fractionToDuration(f);
                          widget.onScrubEnd?.call(target);
                          widget.onSeek(target);
                        }
                      },
                      onTapUp: (details) {
                        if (width <= 0) return;
                        final f =
                            (details.localPosition.dx / width).clamp(0.0, 1.0);
                        widget.onSeek(_fractionToDuration(f));
                      },
                      child: CustomPaint(
                        size: Size(width, 30),
                        painter: _SeekBarPainter(
                          playedFraction: _effectiveFraction,
                          bufferedFraction: _bufferedFraction,
                          hoverFraction: _hoverFraction,
                          accentColor: accent,
                          expanded:
                              _dragFraction != null || _hoverFraction != null,
                          dragging: _dragFraction != null,
                          chapterFractions: _chapterFractions(),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${formatMediaDuration(displayPos)} / ${formatMediaDuration(widget.duration)}',
              style: const TextStyle(
                color: SwColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            if (widget.isSynced)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withAlpha(140),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: SwColors.borderStrong),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: SwColors.success,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'SYNCED CONTROLS',
                      style: TextStyle(
                        color: SwColors.textPrimary,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  List<double> _chapterFractions() {
    final totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0 || widget.chapters.isEmpty) return const [];
    return widget.chapters
        .map((c) => (c.time.inMilliseconds / totalMs).clamp(0.0, 1.0))
        .where((f) => f > 0.0 && f < 1.0)
        .toList();
  }
}

class _SeekBarPainter extends CustomPainter {
  const _SeekBarPainter({
    required this.playedFraction,
    required this.bufferedFraction,
    required this.hoverFraction,
    required this.accentColor,
    required this.expanded,
    required this.dragging,
    required this.chapterFractions,
  });

  final double playedFraction;
  final double bufferedFraction;
  final double? hoverFraction;
  final Color accentColor;
  final bool expanded;
  final bool dragging;
  final List<double> chapterFractions;

  @override
  void paint(Canvas canvas, Size size) {
    final trackHeight = expanded ? 5.5 : 3.5;
    final centerY = size.height / 2;
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, centerY - trackHeight / 2, size.width, trackHeight),
      Radius.circular(trackHeight / 2),
    );

    // Background track
    canvas.drawRRect(
      trackRect,
      Paint()..color = Colors.white.withAlpha(45),
    );

    // Buffered range
    if (bufferedFraction > 0) {
      final bufWidth = size.width * bufferedFraction;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, centerY - trackHeight / 2, bufWidth, trackHeight),
          Radius.circular(trackHeight / 2),
        ),
        Paint()..color = Colors.white.withAlpha(90),
      );
    }

    // Hover preview highlight
    if (hoverFraction != null && hoverFraction! > playedFraction) {
      final hoverWidth = size.width * hoverFraction!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, centerY - trackHeight / 2, hoverWidth, trackHeight),
          Radius.circular(trackHeight / 2),
        ),
        Paint()..color = accentColor.withAlpha(70),
      );
    }

    // Played range
    if (playedFraction > 0) {
      final playWidth = (size.width * playedFraction).clamp(2.0, size.width);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, centerY - trackHeight / 2, playWidth, trackHeight),
          Radius.circular(trackHeight / 2),
        ),
        Paint()..color = accentColor,
      );
    }

    // Chapter markers
    final markerPaint = Paint()..color = Colors.white70;
    for (final f in chapterFractions) {
      final x = size.width * f;
      canvas.drawRect(
        Rect.fromCenter(center: Offset(x, centerY), width: 2, height: 9),
        markerPaint,
      );
    }

    // Thumb dot
    final thumbX = (size.width * playedFraction).clamp(0.0, size.width);
    if (expanded) {
      canvas.drawCircle(
        Offset(thumbX, centerY),
        dragging ? 13.0 : 10.0,
        Paint()..color = accentColor.withAlpha(65),
      );
    }
    canvas.drawCircle(
      Offset(thumbX, centerY),
      dragging ? 8.0 : (expanded ? 6.5 : 5.0),
      Paint()..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(_SeekBarPainter oldDelegate) {
    return oldDelegate.playedFraction != playedFraction ||
        oldDelegate.bufferedFraction != bufferedFraction ||
        oldDelegate.hoverFraction != hoverFraction ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.expanded != expanded ||
        oldDelegate.dragging != dragging ||
        oldDelegate.chapterFractions.length != chapterFractions.length;
  }
}
