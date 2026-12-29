import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/praha_theme.dart';
import 'shimmer.dart';

/// Network artwork with a shimmer placeholder and a tonal fallback so a missing
/// poster never leaves a broken image box.
class RemoteImage extends StatelessWidget {
  const RemoteImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.radius,
    this.fallbackIcon = Icons.movie_creation_outlined,
  });

  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final BorderRadius? radius;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final fallback = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.surfaceHigh, colors.surfaceHigher],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(fallbackIcon, color: colors.mutedDim, size: 30),
    );
    final Widget child;
    if (url.isEmpty) {
      child = fallback;
    } else {
      child = CachedNetworkImage(
        imageUrl: url,
        fit: fit,
        width: width,
        height: height,
        fadeInDuration: const Duration(milliseconds: 220),
        placeholder: (_, _) => ShimmerBox(width: width, height: height, radius: 0),
        errorWidget: (_, _, _) => fallback,
      );
    }
    if (radius == null) return child;
    return ClipRRect(borderRadius: radius!, child: child);
  }
}
