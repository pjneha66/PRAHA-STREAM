import 'package:material_ui/material_ui.dart';

import '../theme/praha_theme.dart';

/// A staggered fade-and-rise entrance. Staggering is an [Interval] on the same
/// implicit animation, so a row of 10 cards costs 10 tweens, not 10 controllers.
class Reveal extends StatelessWidget {
  const Reveal({
    super.key,
    required this.child,
    this.index = 0,
    this.offsetY = 18,
  });

  final Widget child;
  final int index;
  final double offsetY;

  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) return child;
    final delayMs = index.clamp(0, 12) * 45;
    final totalMs = 520 + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(delayMs / totalMs, 1, curve: Curves.easeOutCubic),
      builder: (context, t, built) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, offsetY * (1 - t)), child: built),
      ),
      child: child,
    );
  }
}
