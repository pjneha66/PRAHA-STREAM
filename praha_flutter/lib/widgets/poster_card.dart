import 'package:material_ui/material_ui.dart';

import '../models/media_item.dart';
import '../theme/praha_theme.dart';
import 'glass.dart';
import 'pressable.dart';
import 'remote_image.dart';
import 'reveal.dart';

/// A 2:3 poster card with rating pill, type badge and a hero transition into
/// the details screen. Fill width in a grid ([width] == null) or fix it in a
/// horizontal rail.
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.item,
    this.width,
    this.onTap,
    this.revealIndex = 0,
    this.heroTag,
    this.showRating = true,
  });

  final MediaItem item;
  final double? width;
  final VoidCallback? onTap;
  final int revealIndex;
  final String? heroTag;
  final bool showRating;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final tag = heroTag ?? 'poster-${item.key}';
    final card = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Hero(
          tag: tag,
          child: AspectRatio(
            aspectRatio: 2 / 3,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.line),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 22,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(17),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RemoteImage(url: item.posterUrl, fit: BoxFit.cover),
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.0),
                              Colors.black.withValues(alpha: 0.5),
                            ],
                            stops: const [0.0, 0.62, 1.0],
                          ),
                        ),
                      ),
                    ),
                    if (showRating && item.voteAverage > 0)
                      Positioned(left: 8, top: 8, child: RatingPill(value: item.voteAverage, compact: true)),
                    if (item.type == MediaType.tv)
                      Positioned(
                        right: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                          ),
                          child: Text(
                            'TV',
                            style: context.texts.labelSmall?.copyWith(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 9),
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: context.texts.titleSmall?.copyWith(fontSize: 12.5, height: 1.25, fontWeight: FontWeight.w700),
        ),
        if (item.year.isNotEmpty || item.type == MediaType.tv) ...[
          const SizedBox(height: 2),
          Text(
            [if (item.year.isNotEmpty) item.year, item.typeLabel].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5),
          ),
        ],
      ],
    );

    final tappable = Pressable(
      onTap: onTap,
      scale: 0.95,
      child: card,
    );
    final sized = width == null ? tappable : SizedBox(width: width, child: tappable);
    if (revealIndex < 0) return sized;
    return Reveal(index: revealIndex, child: sized);
  }
}

/// A wide card used for "Continue watching" and episode rows.
class ProgressCard extends StatelessWidget {
  const ProgressCard({
    super.key,
    required this.item,
    required this.progress,
    this.subtitle,
    this.onTap,
    this.onRemove,
  });

  final MediaItem item;
  final double progress;
  final String? subtitle;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GlassCard(
      padding: const EdgeInsets.all(10),
      radius: 24,
      onTap: onTap,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: 132,
              height: 76,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RemoteImage(
                    url: item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl,
                    fallbackIcon: Icons.play_circle_outline_rounded,
                  ),
                  const Center(
                    child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleMedium),
                const SizedBox(height: 3),
                Text(
                  subtitle ?? [if (item.year.isNotEmpty) item.year, item.typeLabel].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.bodySmall?.copyWith(color: colors.muted),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: Stack(
                    children: [
                      Container(height: 4, color: colors.surfaceHigher),
                      FractionallySizedBox(
                        widthFactor: progress.clamp(0.02, 1.0),
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(gradient: colors.accentGradient),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (onRemove != null)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: GlassIconButton(
                icon: Icons.close_rounded,
                size: 34,
                iconSize: 17,
                onTap: onRemove,
              ),
            ),
        ],
      ),
    );
  }
}
