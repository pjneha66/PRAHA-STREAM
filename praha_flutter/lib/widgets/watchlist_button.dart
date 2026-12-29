import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/media_item.dart';
import '../services/app_state.dart';
import '../theme/praha_theme.dart';
import 'pressable.dart';
import 'spark_burst.dart';

/// The watchlist toggle used on details and anywhere a bookmark is needed.
/// Saving a title fires the reactive spark burst.
class WatchlistButton extends StatefulWidget {
  const WatchlistButton({super.key, required this.item, this.size = 52, this.showLabel = false});

  final MediaItem item;
  final double size;
  final bool showLabel;

  @override
  State<WatchlistButton> createState() => _WatchlistButtonState();
}

class _WatchlistButtonState extends State<WatchlistButton> {
  int _pulse = 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final saved = context.select<AppState, bool>((app) => app.isInWatchlist(widget.item));
    final button = SparkBurst(
      trigger: _pulse,
      child: Pressable(
        scale: 0.9,
        onTap: () {
          final added = context.read<AppState>().toggleWatchlist(widget.item);
          if (added) setState(() => _pulse++);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          height: widget.size,
          width: widget.showLabel ? null : widget.size,
          padding: widget.showLabel ? const EdgeInsets.symmetric(horizontal: 18) : null,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.showLabel ? 99 : widget.size / 2),
            color: saved ? colors.accent : colors.surfaceHigh.withValues(alpha: 0.8),
            border: Border.all(color: saved ? Colors.transparent : colors.lineStrong),
            boxShadow: saved
                ? [BoxShadow(color: colors.accent.withValues(alpha: 0.3), blurRadius: 22, offset: const Offset(0, 8))]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                saved ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
                size: widget.size * 0.42,
                color: saved ? colors.accentInk : colors.text,
              ),
              if (widget.showLabel) ...[
                const SizedBox(width: 8),
                Text(
                  saved ? 'Saved' : 'Watchlist',
                  style: context.texts.labelLarge?.copyWith(
                    color: saved ? colors.accentInk : colors.text,
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return button;
  }
}
