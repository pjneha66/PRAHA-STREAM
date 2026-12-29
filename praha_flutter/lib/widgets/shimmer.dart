import 'package:material_ui/material_ui.dart';

import '../theme/praha_theme.dart';

/// A soft travelling sheen used while content loads. Static under reduced
/// motion so the skeleton never flickers.
class ShimmerBox extends StatefulWidget {
  const ShimmerBox({
    super.key,
    this.width,
    this.height,
    this.radius = 14,
  });

  final double? width;
  final double? height;
  final double radius;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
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
    final borderRadius = BorderRadius.circular(widget.radius);
    final base = colors.surfaceHigh;
    final highlight = Color.lerp(colors.surfaceHigh, colors.surfaceHigher, 1)!.withValues(alpha: 1);

    if (reduce) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(color: base, borderRadius: borderRadius),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment(-1 - 2 * t + 1, 0),
              end: Alignment(1 - 2 * t + 1, 0),
              colors: [base, highlight, base],
              stops: const [0.25, 0.5, 0.75],
            ),
          ),
        );
      },
    );
  }
}

/// Placeholder for a horizontal poster row while TMDB answers.
class SkeletonRow extends StatelessWidget {
  const SkeletonRow({super.key, this.height = 250});

  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ShimmerBox(width: 132, height: 198, radius: 18),
            const SizedBox(height: 10),
            const ShimmerBox(width: 104, height: 11, radius: 6),
            const SizedBox(height: 6),
            ShimmerBox(width: 48, height: 9, radius: 6),
          ],
        ),
      ),
    );
  }
}

/// Placeholder grid used by Discover and the Library.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key, this.count = 6});

  final int count;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 140,
        mainAxisSpacing: 16,
        crossAxisSpacing: 12,
        childAspectRatio: 0.56,
      ),
      itemCount: count,
      itemBuilder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Expanded(child: ShimmerBox(radius: 18)),
          const SizedBox(height: 8),
          const ShimmerBox(width: 92, height: 10, radius: 6),
          const SizedBox(height: 6),
          ShimmerBox(width: 40, height: 9, radius: 6),
        ],
      ),
    );
  }
}
