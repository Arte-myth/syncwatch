import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Elevated dark glass/gradient card used across SyncWatch screens.
class SwSurfaceCard extends StatelessWidget {
  const SwSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.borderRadius = 20,
    this.accentBorder,
    this.glowColor,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? accentBorder;
  final Color? glowColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final border = Border.all(
      color: accentBorder ?? SwColors.border,
      width: accentBorder != null ? 1.2 : 1,
    );

    final box = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF151825),
            Color(0xFF10121B),
          ],
        ),
        border: border,
        boxShadow: [
          if (glowColor != null)
            BoxShadow(
              color: glowColor!,
              blurRadius: 28,
              spreadRadius: -8,
              offset: const Offset(0, 10),
            )
          else
            const BoxShadow(
              color: Color(0x55000000),
              blurRadius: 20,
              offset: Offset(0, 8),
            ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );

    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(borderRadius),
        onTap: onTap,
        child: box,
      ),
    );
  }
}

/// Frosted glass pill container for overlays, status tags, and badges.
class SwGlassPill extends StatelessWidget {
  const SwGlassPill({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    this.color,
    this.borderColor,
    this.onTap,
    this.blur = 10,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final pill = ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: color ?? const Color(0xB8141724),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor ?? SwColors.borderStrong),
          ),
          child: child,
        ),
      ),
    );

    if (onTap == null) return pill;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: pill,
      ),
    );
  }
}

/// Pulsing live indicator dot used for room sync status and speaking rings.
class SwPulseDot extends StatefulWidget {
  const SwPulseDot({
    super.key,
    required this.color,
    this.size = 8,
    this.pulse = true,
  });

  final Color color;
  final double size;
  final bool pulse;

  @override
  State<SwPulseDot> createState() => _SwPulseDotState();
}

class _SwPulseDotState extends State<SwPulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    if (widget.pulse) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(SwPulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulse && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    } else if (!widget.pulse && _ctrl.isAnimating) {
      _ctrl.stop();
      _ctrl.value = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final glow = widget.pulse ? (0.3 + _ctrl.value * 0.5) : 0.25;
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color,
            boxShadow: [
              BoxShadow(
                color: widget.color.withAlpha((glow * 255).round()),
                blurRadius: widget.size * 1.4,
                spreadRadius: widget.size * 0.2,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Staggered entrance animation (fade + slight upward slide).
class SwEntrance extends StatelessWidget {
  const SwEntrance({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.offsetY = 16,
  });

  final Widget child;
  final int delayMs;
  final double offsetY;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 340 + delayMs),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) {
        final delayed = delayMs == 0
            ? t
            : ((t * (340 + delayMs) - delayMs) / 340).clamp(0.0, 1.0);
        final eased = Curves.easeOutCubic.transform(delayed);
        return Opacity(
          opacity: eased,
          child: Transform.translate(
            offset: Offset(0, offsetY * (1 - eased)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Section header with icon badge + optional subtitle for approachable settings.
class SwSectionHeader extends StatelessWidget {
  const SwSectionHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.accent,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final c = accent ?? Theme.of(context).colorScheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: c.withAlpha(32),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.withAlpha(80)),
          ),
          child: Icon(icon, size: 18, color: c),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: SwColors.textPrimary,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: SwColors.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Brand mark widget for SyncWatch.
class SwBrandLogo extends StatelessWidget {
  const SwBrandLogo({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cs.primary, cs.secondary],
        ),
        boxShadow: [
          BoxShadow(
            color: cs.primary.withAlpha(90),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(
        Icons.play_arrow_rounded,
        color: Colors.white,
        size: size * 0.65,
      ),
    );
  }
}
