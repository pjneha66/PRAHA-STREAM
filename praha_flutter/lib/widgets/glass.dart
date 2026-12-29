import 'package:material_ui/material_ui.dart';

import '../theme/praha_theme.dart';
import 'pressable.dart';

/// The frosted, hairline-bordered card every panel in the app is built on.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.onTap,
    this.onLongPress,
    this.glow = false,
    this.tint,
    this.gradient,
    this.border,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool glow;
  final Color? tint;
  final Gradient? gradient;
  final BoxBorder? border;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final top = (tint ?? colors.surfaceHigh).withValues(alpha: 0.94);
    final bottom = colors.surface.withValues(alpha: 0.94);
    final box = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: gradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [top, bottom],
            ),
        border: border ?? Border.all(color: colors.line, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.38),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
          if (glow)
            BoxShadow(
              color: colors.accent.withValues(alpha: 0.16),
              blurRadius: 38,
              offset: const Offset(0, 8),
            ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null && onLongPress == null) return box;
    return Pressable(onTap: onTap, onLongPress: onLongPress, scale: 0.985, child: box);
  }
}

/// A circular glass button used in headers and over artwork.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.size = 44,
    this.iconSize = 21,
    this.accent = false,
    this.badge = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final double iconSize;
  final bool accent;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final button = Pressable(
      onTap: onTap,
      scale: 0.9,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: accent ? colors.accent : colors.surfaceHigh.withValues(alpha: 0.7),
          border: Border.all(color: accent ? Colors.transparent : colors.lineStrong),
          boxShadow: accent
              ? [BoxShadow(color: colors.accent.withValues(alpha: 0.35), blurRadius: 22, offset: const Offset(0, 6))]
              : null,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(icon, size: iconSize, color: accent ? colors.accentInk : colors.text),
            if (badge)
              Positioned(
                top: 9,
                right: 9,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: colors.danger, shape: BoxShape.circle, border: Border.all(color: colors.surfaceHigh, width: 1.5)),
                ),
              ),
          ],
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// The signature call-to-action: an aurora gradient pill with a soft glow.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.busy = false,
    this.expand = false,
    this.height = 52,
    this.muted = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool busy;
  final bool expand;
  final double height;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final disabled = busy || onTap == null;
    final content = Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: muted ? null : colors.accentGradient,
        color: muted ? colors.surfaceHigher : null,
        border: muted ? Border.all(color: colors.lineStrong) : null,
        boxShadow: muted || disabled
            ? null
            : [
                BoxShadow(
                  color: colors.accent.withValues(alpha: 0.32),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                  spreadRadius: -4,
                ),
              ],
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: muted ? colors.text : colors.accentInk,
              ),
            )
          else if (icon != null)
            Icon(icon, size: 20, color: muted ? colors.text : colors.accentInk),
          if (busy || icon != null) const SizedBox(width: 9),
          Text(
            label,
            style: context.texts.labelLarge?.copyWith(
              color: muted ? colors.text : colors.accentInk,
              fontWeight: FontWeight.w800,
              fontSize: 14.5,
              letterSpacing: -0.1,
            ),
          ),
        ],
      ),
    );
    return Opacity(
      opacity: disabled && !busy ? 0.55 : 1,
      child: Pressable(
        onTap: disabled ? null : onTap,
        scale: 0.96,
        child: expand ? SizedBox(width: double.infinity, child: content) : content,
      ),
    );
  }
}

/// A selectable pill for filters and genres.
class AuroraChip extends StatelessWidget {
  const AuroraChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    this.count,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Pressable(
      onTap: onTap,
      scale: 0.94,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: selected ? colors.accentGradient : null,
          color: selected ? null : colors.surfaceHigh.withValues(alpha: 0.86),
          border: Border.all(color: selected ? Colors.transparent : colors.line),
          boxShadow: selected
              ? [BoxShadow(color: colors.accent.withValues(alpha: 0.26), blurRadius: 18, offset: const Offset(0, 6))]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: selected ? colors.accentInk : colors.muted),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: context.texts.labelMedium?.copyWith(
                color: selected ? colors.accentInk : colors.muted,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              Text(
                '$count',
                style: context.texts.labelSmall?.copyWith(
                  color: (selected ? colors.accentInk : colors.muted).withValues(alpha: 0.6),
                  fontSize: 10.5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The bold label above every content row or settings group.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.onTrailingTap,
    this.caps = false,
  });

  final String title;
  final String? trailing;
  final VoidCallback? onTrailingTap;
  final bool caps;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Padding(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              caps ? title.toUpperCase() : title,
              style: caps
                  ? context.texts.labelMedium?.copyWith(
                      color: colors.mutedDim,
                      fontSize: 11,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w800,
                    )
                  : context.texts.titleLarge?.copyWith(fontSize: 18.5, letterSpacing: -0.3),
            ),
          ),
          if (trailing != null)
            Pressable(
              onTap: onTrailingTap,
              scale: 0.94,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    trailing!,
                    style: context.texts.labelMedium?.copyWith(color: colors.accent, fontSize: 12.5),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 18, color: colors.accent),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Star + score badge drawn over posters and in details.
class RatingPill extends StatelessWidget {
  const RatingPill({super.key, required this.value, this.compact = false});

  final double value;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10, vertical: compact ? 4 : 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, color: Color(0xFFFFD45C), size: 13),
          const SizedBox(width: 3),
          Text(
            value.toStringAsFixed(1),
            style: context.texts.labelSmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: compact ? 10.5 : 12,
            ),
          ),
        ],
      ),
    );
  }
}

/// Small metadata tag ("TV", "4K", a genre…).
class MetaTag extends StatelessWidget {
  const MetaTag({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceHigher.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.line),
      ),
      child: Text(
        label,
        style: context.texts.labelSmall?.copyWith(color: colors.muted, fontSize: 10.5, letterSpacing: 0.2),
      ),
    );
  }
}

/// Empty / onboarding state with a glowing icon medallion.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [colors.accent.withValues(alpha: 0.18), colors.accentAlt.withValues(alpha: 0.08)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: colors.accent.withValues(alpha: 0.3)),
                boxShadow: [BoxShadow(color: colors.accent.withValues(alpha: 0.16), blurRadius: 40, spreadRadius: 2)],
              ),
              child: Icon(icon, size: 38, color: colors.accent),
            ),
            const SizedBox(height: 22),
            Text(title, textAlign: TextAlign.center, style: context.texts.headlineSmall),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: context.texts.bodyMedium),
            if (action != null) ...[const SizedBox(height: 22), action!],
          ],
        ),
      ),
    );
  }
}

/// The PRAHA mark: gradient squircle with the play glyph.
class PrahaMark extends StatelessWidget {
  const PrahaMark({super.key, this.size = 38});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: colors.accentGradient,
        borderRadius: BorderRadius.circular(size * 0.32),
        boxShadow: [
          BoxShadow(
            color: colors.accent.withValues(alpha: 0.4),
            blurRadius: size * 0.55,
            offset: Offset(0, size * 0.18),
          ),
        ],
      ),
      child: Icon(
        Icons.play_arrow_rounded,
        color: colors.accentInk,
        size: size * 0.66,
      ),
    );
  }
}

/// The wordmark used in headers and the settings hero.
class PrahaWordmark extends StatelessWidget {
  const PrahaWordmark({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PrahaMark(size: compact ? 30 : 36),
        const SizedBox(width: 10),
        Text(
          'PRAHA',
          style: context.texts.titleLarge?.copyWith(
            fontSize: compact ? 16 : 19,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.6,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          'STREAM',
          style: context.texts.labelMedium?.copyWith(
            color: colors.muted,
            fontSize: compact ? 9.5 : 11,
            letterSpacing: 2.4,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

/// A rounded square avatar showing an addon's first letter.
class LetterBadge extends StatelessWidget {
  const LetterBadge({super.key, required this.text, this.size = 44});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        gradient: LinearGradient(
          colors: [
            colors.accent.withValues(alpha: 0.28),
            colors.accentAlt.withValues(alpha: 0.16),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: colors.accent.withValues(alpha: 0.35)),
      ),
      child: Text(
        text.isEmpty ? '?' : text.characters.first.toUpperCase(),
        style: context.texts.titleMedium?.copyWith(
          color: colors.accent,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.4,
        ),
      ),
    );
  }
}

/// A responsive grid delegate shared by poster grids (Discover, Watchlist).
const SliverGridDelegateWithMaxCrossAxisExtent posterGridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 140,
  mainAxisSpacing: 18,
  crossAxisSpacing: 12,
  childAspectRatio: 0.54,
);
