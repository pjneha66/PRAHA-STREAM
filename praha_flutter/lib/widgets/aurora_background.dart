import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/praha_theme.dart';

/// The slow-moving aurora glow that sits behind every screen. One repaint-bound
/// painter, no blur filters, so it stays cheap on phones; with reduced motion
/// it renders a single static frame instead of animating.
class AuroraBackground extends StatefulWidget {
  const AuroraBackground({super.key});

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 26),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      if (_controller.isAnimating) _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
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
    final reduce = context.reduceMotion;
    return RepaintBoundary(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: _AuroraPainter(
              t: reduce ? 0.18 : _controller.value,
              colors: colors,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter({required this.t, required this.colors});

  final double t;
  final PrahaColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;
    final full = Rect.fromLTWH(0, 0, w, h);

    final base = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [const Color(0xFF0A0F18), colors.bg],
      ).createShader(full);
    canvas.drawRect(full, base);

    void blob(Offset center, double radius, Color color, double alpha) {
      if (radius <= 0) return;
      final rect = Rect.fromCircle(center: center, radius: radius);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: alpha), color.withValues(alpha: 0)],
        ).createShader(rect);
      canvas.drawCircle(center, radius, paint);
    }

    final tau = math.pi * 2;
    final c1 = Offset(
      w * (0.22 + 0.08 * math.sin(t * tau)),
      h * (0.16 + 0.05 * math.cos(t * tau)),
    );
    blob(c1, w * 0.85, colors.accent, 0.17);

    final c2 = Offset(
      w * (0.86 + 0.06 * math.cos(t * tau + 1.2)),
      h * (0.30 + 0.06 * math.sin(t * tau + 0.6)),
    );
    blob(c2, w * 0.75, colors.accentAlt, 0.11);

    final c3 = Offset(
      w * (0.55 + 0.10 * math.sin(t * tau + 2.4)),
      h * (0.80 + 0.04 * math.cos(t * tau + 1.7)),
    );
    blob(c3, w * 0.95, colors.glow, 0.13);
  }

  @override
  bool shouldRepaint(_AuroraPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.colors != colors;
}
