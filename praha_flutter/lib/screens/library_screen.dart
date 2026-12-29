import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../navigation.dart';
import '../services/app_state.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/poster_card.dart';

/// Library: continue watching and the watchlist, stored per device.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.onDiscover});

  final VoidCallback? onDiscover;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  bool _showWatchlist = false;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final continuing = app.continueWatching;
    final watchlist = app.watchlist;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset + 16, PrahaSpace.pageH, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Library', style: context.texts.displayLarge?.copyWith(fontSize: 32)),
              const SizedBox(height: 4),
              Text(
                '${continuing.length} in progress · ${watchlist.length} saved',
                style: context.texts.bodyMedium,
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: colors.surfaceHigh.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: colors.line),
                ),
                child: Row(
                  children: [
                    Expanded(child: _SegmentButton(label: 'Continue', selected: !_showWatchlist, onTap: () => setState(() => _showWatchlist = false))),
                    Expanded(child: _SegmentButton(label: 'Watchlist', selected: _showWatchlist, onTap: () => setState(() => _showWatchlist = true))),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _showWatchlist
              ? _buildWatchlist(context, app, watchlist, colors)
              : _buildContinue(context, app, continuing, colors),
        ),
      ],
    );
  }

  Widget _buildContinue(BuildContext context, AppState app, List<dynamic> continuing, PrahaColors colors) {
    if (continuing.isEmpty) {
      return EmptyState(
        icon: Icons.play_circle_outline_rounded,
        title: 'Nothing in progress',
        message: 'Start a film or an episode and your place stays here — even after you close the app.',
        action: widget.onDiscover == null
            ? null
            : GradientButton(label: 'Find something', icon: Icons.explore_rounded, onTap: widget.onDiscover),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 18, PrahaSpace.pageH, 120),
      itemCount: continuing.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final entry = continuing[index];
        final subtitleParts = <String>[
          if ((entry.episodeLabel as String?)?.isNotEmpty ?? false) entry.episodeLabel as String,
          if ((entry.remainingLabel as String).isNotEmpty) entry.remainingLabel as String,
        ];
        return ProgressCard(
          item: entry.media,
          progress: entry.progress,
          subtitle: subtitleParts.isEmpty ? null : subtitleParts.join(' · '),
          onTap: () => openDetails(context, entry.media),
          onRemove: () => app.clearProgress(entry.media),
        );
      },
    );
  }

  Widget _buildWatchlist(BuildContext context, AppState app, List<dynamic> watchlist, PrahaColors colors) {
    if (watchlist.isEmpty) {
      return const EmptyState(
        icon: Icons.bookmark_add_outlined,
        title: 'Your watchlist is empty',
        message: 'Tap the bookmark on any title and it lands here, ready for later.',
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 18, PrahaSpace.pageH, 120),
      gridDelegate: posterGridDelegate,
      itemCount: watchlist.length,
      itemBuilder: (context, index) {
        final item = watchlist[index];
        return GestureDetector(
          onLongPress: () {
            app.removeFromWatchlist(item);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Removed “${item.title}” from your watchlist')),
            );
          },
          child: PosterCard(
            item: item,
            revealIndex: index > 12 ? 12 : index,
            onTap: () => openDetails(context, item),
          ),
        );
      },
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: selected ? colors.accentGradient : null,
        ),
        child: Text(
          label,
          style: context.texts.labelLarge?.copyWith(
            color: selected ? colors.accentInk : colors.muted,
            fontSize: 13,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
