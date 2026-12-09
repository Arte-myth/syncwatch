import 'package:material_ui/material_ui.dart';

import '../../../core/player/player_ui_state.dart';

/// Formats a [Duration] as `MM:SS` or `H:MM:SS`.
String formatMediaDuration(Duration d) {
  final clamped = d.isNegative ? Duration.zero : d;
  final hours = clamped.inHours;
  final mins = clamped.inMinutes.remainder(60).toString().padLeft(2, '0');
  final secs = clamped.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mins:$secs' : '$mins:$secs';
}

/// Custom seek bar rendering buffered range, played range, chapter ticks, and
/// a floating time preview while scrubbing.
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
    final colorScheme = Theme.of(context).colorScheme;
    final accent = widget.isSynced ? colorScheme.primary : Colors.white;
    final displayPos = _dragFraction != null
        ? _fractionToDuration(_dragFraction!)
        : widget.position;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_dragFraction != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: accent.withAlpha(180)),
              ),
              child: Text(
                formatMediaDuration(displayPos),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        SizedBox(
          height: 36,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return GestureDetector(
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
                  final f = (details.localPosition.dx / width).clamp(0.0, 1.0);
                  widget.onSeek(_fractionToDuration(f));
                },
                child: CustomPaint(
                  size: Size(width, 36),
                  painter: _SeekBarPainter(
                    playedFraction: _effectiveFraction,
                    bufferedFraction: _bufferedFraction,
                    accentColor: accent,
                    dragging: _dragFraction != null,
                    chapterFractions: _chapterFractions(),
                  ),
                ),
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
                color: Colors.white,
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            if (widget.isSynced)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withAlpha(50),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: colorScheme.primary.withAlpha(140)),
                ),
                child: const Text(
                  'SYNCED CONTROLS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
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
    required this.accentColor,
    required this.dragging,
    required this.chapterFractions,
  });

  final double playedFraction;
  final double bufferedFraction;
  final Color accentColor;
  final bool dragging;
  final List<double> chapterFractions;

  @override
  void paint(Canvas canvas, Size size) {
    const trackHeight = 4.0;
    final centerY = size.height / 2;
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, centerY - trackHeight / 2, size.width, trackHeight),
      const Radius.circular(2),
    );

    // Background track
    canvas.drawRRect(
      trackRect,
      Paint()..color = Colors.white24,
    );

    // Buffered range
    if (bufferedFraction > 0) {
      final bufWidth = size.width * bufferedFraction;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, centerY - trackHeight / 2, bufWidth, trackHeight),
          const Radius.circular(2),
        ),
        Paint()..color = Colors.white54,
      );
    }

    // Played range
    if (playedFraction > 0) {
      final playWidth = size.width * playedFraction;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, centerY - trackHeight / 2, playWidth, trackHeight),
          const Radius.circular(2),
        ),
        Paint()..color = accentColor,
      );
    }

    // Chapter markers
    final markerPaint = Paint()..color = Colors.amberAccent;
    for (final f in chapterFractions) {
      final x = size.width * f;
      canvas.drawRect(
        Rect.fromCenter(center: Offset(x, centerY), width: 2, height: 8),
        markerPaint,
      );
    }

    // Thumb
    final thumbX = (size.width * playedFraction).clamp(0.0, size.width);
    canvas.drawCircle(
      Offset(thumbX, centerY),
      dragging ? 9.0 : 6.5,
      Paint()..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(_SeekBarPainter oldDelegate) {
    return oldDelegate.playedFraction != playedFraction ||
        oldDelegate.bufferedFraction != bufferedFraction ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.dragging != dragging ||
        oldDelegate.chapterFractions.length != chapterFractions.length;
  }
}
