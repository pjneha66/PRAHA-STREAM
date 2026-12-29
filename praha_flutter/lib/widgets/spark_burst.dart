import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/praha_theme.dart';

/// A reactive burst: bump [trigger] and particles fly out of [child] while the
/// child pulses. Used when a title lands in the watchlist. Renders nothing
/// extra under reduced motion.
class SparkBurst extends StatefulWidget {
  const SparkBurst({
    super.key,
    required this.trigger,
    required this.child,
    this.color,
    this.count = 12,
  });

  final int trigger;
  final Widget child;
  final Color? color;
  final int count;

  @override
  State<SparkBurst> createState() => _SparkBurstState();
}

class _SparkBurstState extends State<SparkBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );

  @override
  void didUpdateWidget(SparkBurst oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trigger != oldWidget.trigger && !context.reduceMotion) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final burstColor = widget.color ?? colors.accent;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final pulse = _controller.isAnimating ? 1 + 0.22 * math.sin(t * math.pi) : 1.0;
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            if (_controller.isAnimating)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _SparkPainter(
                      t: t,
                      color: burstColor,
                      alt: colors.accentAlt,
                      count: widget.count,
                    ),
                  ),
                ),
              ),
            Transform.scale(scale: pulse, child: child),
          ],
        );
      },
      child: widget.child,
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter({required this.t, required this.color, required this.alt, required this.count});

  final double t;
  final Color color;
  final Color alt;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    final maxRadius = size.longestSide * 1.05;
    final eased = Curves.easeOutCubic.transform(t);
    final fade = (1 - t).clamp(0.0, 1.0);
    for (var i = 0; i < count; i++) {
      final angle = (i / count) * math.pi * 2 + 0.35;
      final distance = 10 + eased * maxRadius * (i.isEven ? 1.0 : 0.72);
      final position = center + Offset(math.cos(angle), math.sin(angle)) * distance;
      final radius = (i % 3 == 0 ? 3.2 : 2.0) * fade;
      final paint = Paint()..color = (i.isEven ? color : alt).withValues(alpha: fade * 0.9);
      canvas.drawCircle(position, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_SparkPainter oldDelegate) => oldDelegate.t != t || oldDelegate.color != color;
}
