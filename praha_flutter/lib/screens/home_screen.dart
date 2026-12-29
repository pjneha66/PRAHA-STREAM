import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/media_item.dart';
import '../navigation.dart';
import '../services/app_state.dart';
import '../services/tmdb_client.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/poster_card.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import '../widgets/spark_burst.dart';
import 'aurora_pick_sheet.dart';
import 'settings_screen.dart';

class _RowData {
  final String title;
  final List<MediaItem> items;
  const _RowData(this.title, this.items);
}

/// Home: a spotlight carousel of what's trending, then TMDB-powered rows and a
/// personalised "Because you watched" shelf built from local progress.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onOpenTab});

  /// Lets the header jump to Discover (search) or Settings.
  final ValueChanged<int> onOpenTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const int _discoverTab = 1;
  static const int _liveTvTab = 3;

  bool _loading = false;
  String? _error;
  List<MediaItem> _spotlight = const [];
  List<_RowData> _rows = const [];
  List<MediaItem> _because = const [];
  String? _becauseTitle;
  String _lastKey = '\u0000';
  Future<void>? _inflight;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final key = context.watch<AppState>().tmdbKey;
    if (key != _lastKey) {
      _lastKey = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final tmdb = app.tmdb;
    if (tmdb == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
          _spotlight = const [];
          _rows = const [];
          _because = const [];
          _becauseTitle = null;
        });
      }
      return;
    }
    if (_inflight != null) return _inflight;
    final future = _doLoad(app, tmdb);
    _inflight = future;
    try {
      await future;
    } finally {
      _inflight = null;
    }
  }

  Future<void> _doLoad(AppState app, TmdbClient tmdb) async {
    if (mounted) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        tmdb.trending(),
        tmdb.popularMovies(),
        tmdb.topRatedMovies(),
        tmdb.popularTv(),
        tmdb.topRatedTv(),
      ]);
      final trending = results[0];
      final spotlight = trending.where((item) => item.backdropPath != null).take(6).toList();
      final rows = <_RowData>[
        _RowData('Trending this week', trending),
        _RowData('Popular movies', results[1]),
        _RowData('Top rated movies', results[2]),
        _RowData('Popular series', results[3]),
        _RowData('Top rated series', results[4]),
      ].where((row) => row.items.isNotEmpty).toList();

      // "Because you watched…" — take the newest thing being watched (or the
      // newest watchlist title) and pull its TMDB recommendations. Failures
      // never break Home; the row simply stays hidden.
      List<MediaItem> because = const [];
      String? becauseTitle;
      final seed = app.continueWatching.isNotEmpty
          ? app.continueWatching.first.media
          : (app.watchlist.isNotEmpty ? app.watchlist.first : null);
      if (seed != null) {
        try {
          final details = await tmdb.details(seed);
          if (details.similar.isNotEmpty) {
            because = details.similar;
            becauseTitle = seed.title;
          }
        } catch (_) {
          because = const [];
        }
      }

      if (!mounted) return;
      setState(() {
        _spotlight = spotlight.isEmpty
            ? trending.where((item) => item.backdropPath != null).take(6).toList()
            : spotlight;
        _rows = rows;
        _because = because;
        _becauseTitle = becauseTitle;
        _error = null;
      });
    } on TmdbException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Something went wrong while loading Home.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    return RefreshIndicator(
      color: colors.accent,
      backgroundColor: colors.surfaceHigh,
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset + 14, PrahaSpace.pageH, 14),
              child: Row(
                children: [
                  const PrahaWordmark(),
                  const Spacer(),
                  GlassIconButton(
                    icon: Icons.search_rounded,
                    tooltip: 'Search',
                    onTap: () => widget.onOpenTab(_discoverTab),
                  ),
                  const SizedBox(width: 10),
                  GlassIconButton(
                    icon: Icons.settings_rounded,
                    tooltip: 'Settings',
                    onTap: () => Navigator.of(context).push(prahaRoute(SettingsScreen(
                      onOpenLiveTv: () {
                        Navigator.of(context).pop();
                        widget.onOpenTab(_liveTvTab);
                      },
                    ))),
                  ),
                ],
              ),
            ),
          ),
          if (!app.hasTmdb)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _ConnectPanel(onConnected: _load, onDiscover: () => widget.onOpenTab(_discoverTab)),
            )
          else if (_loading && _rows.isEmpty && _spotlight.isEmpty)
            const SliverToBoxAdapter(child: _HomeSkeleton())
          else if (_error != null && _rows.isEmpty && _spotlight.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.cloud_off_rounded,
                title: 'Home couldn’t load',
                message: _error!,
                action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
              ),
            )
          else ...[
            if (_spotlight.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: _Spotlight(items: _spotlight),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 22),
                child: _AuroraPickBanner(
                  onTap: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const AuroraPickSheet(),
                  ),
                ),
              ),
            ),
            if (_because.isNotEmpty && _becauseTitle != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 22),
                  child: _PosterRow(title: 'Because you watched $_becauseTitle', items: _because),
                ),
              ),
            for (final row in _rows)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 22),
                  child: _PosterRow(title: row.title, items: row.items),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ],
        ],
      ),
    );
  }
}

class _ConnectPanel extends StatefulWidget {
  const _ConnectPanel({required this.onConnected, required this.onDiscover});

  final Future<void> Function() onConnected;
  final VoidCallback onDiscover;

  @override
  State<_ConnectPanel> createState() => _ConnectPanelState();
}

class _ConnectPanelState extends State<_ConnectPanel> {
  final _controller = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_busy) return;
    final key = _controller.text.trim();
    if (key.isEmpty) {
      setState(() => _error = 'Paste your TMDB API key (v3) or read access token (v4).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    FocusScope.of(context).unfocus();
    try {
      await context.read<AppState>().saveTmdbKey(key);
      await widget.onConnected();
    } on TmdbException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not verify that key. Check your connection.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 120),
      child: Reveal(
        child: GlassCard(
          glow: true,
          padding: const EdgeInsets.all(22),
          radius: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [colors.accent.withValues(alpha: 0.22), colors.accentAlt.withValues(alpha: 0.1)],
                  ),
                  border: Border.all(color: colors.accent.withValues(alpha: 0.35)),
                ),
                child: Icon(Icons.auto_awesome_rounded, color: colors.accent, size: 26),
              ),
              const SizedBox(height: 18),
              Text('Connect TMDB', style: context.texts.headlineMedium),
              const SizedBox(height: 8),
              Text(
                'PRAHA reads its posters, ratings and episode lists from TMDB with your own free API key. The key stays on this device.',
                style: context.texts.bodyMedium,
              ),
              const SizedBox(height: 18),
              Container(
                decoration: BoxDecoration(
                  color: colors.bgSoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _error != null ? colors.danger : colors.lineStrong),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    Icon(Icons.vpn_key_rounded, size: 18, color: colors.mutedDim),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        obscureText: _obscure,
                        enabled: !_busy,
                        style: context.texts.bodyLarge?.copyWith(fontSize: 14),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'TMDB API key or read token',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim),
                        ),
                        onSubmitted: (_) => _connect(),
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 19, color: colors.muted),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
              ],
              const SizedBox(height: 16),
              GradientButton(
                label: 'Connect TMDB',
                icon: Icons.link_rounded,
                busy: _busy,
                expand: true,
                onTap: _connect,
              ),
              const SizedBox(height: 10),
              Center(
                child: Pressable(
                  onTap: () => launchUrl(Uri.parse('https://www.themoviedb.org/settings/api'), mode: LaunchMode.externalApplication),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Text(
                      'How to get a free key?',
                      style: context.texts.labelMedium?.copyWith(color: colors.accent, fontSize: 12.5),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'No streams are bundled — add Stremio addons under Settings → Extensions to pick sources.',
                style: context.texts.bodySmall?.copyWith(color: colors.mutedDim),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: const [
        Padding(
          padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, 4, PrahaSpace.pageH, 22),
          child: ShimmerBox(height: 400, radius: 28),
        ),
        Padding(
          padding: EdgeInsets.only(bottom: 18),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
            child: Align(alignment: Alignment.centerLeft, child: ShimmerBox(width: 160, height: 16, radius: 8)),
          ),
        ),
        SkeletonRow(),
        SizedBox(height: 22),
        SkeletonRow(),
        SizedBox(height: 120),
      ],
    );
  }
}

class _PosterRow extends StatelessWidget {
  const _PosterRow({required this.title, required this.items});

  final String title;
  final List<MediaItem> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title),
        SizedBox(
          height: 258,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              return PosterCard(
                item: item,
                width: 132,
                revealIndex: index,
                onTap: () => openDetails(context, item),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Spotlight extends StatefulWidget {
  const _Spotlight({required this.items});

  final List<MediaItem> items;

  @override
  State<_Spotlight> createState() => _SpotlightState();
}

class _SpotlightState extends State<_Spotlight> {
  late final PageController _controller = PageController(viewportFraction: 0.9);
  Timer? _timer;
  int _current = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    if (widget.items.length < 2) return;
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || _dragging || context.reduceMotion) return;
      if (!_controller.hasClients) return;
      final next = (_current + 1) % widget.items.length;
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 620),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Column(
      children: [
        SizedBox(
          height: 400,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollStartNotification) _dragging = true;
              if (notification is ScrollEndNotification) _dragging = false;
              return false;
            },
            child: PageView.builder(
              controller: _controller,
              itemCount: widget.items.length,
              onPageChanged: (index) => setState(() => _current = index),
              itemBuilder: (context, index) {
                final item = widget.items[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: _SpotlightCard(item: item, active: index == _current),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (widget.items.length > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.items.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _current ? 22 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: i == _current ? colors.accent : colors.mutedDim.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _SpotlightCard extends StatelessWidget {
  const _SpotlightCard({required this.item, required this.active});

  final MediaItem item;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final reduced = context.reduceMotion;
    final image = Hero(
      tag: 'poster-${item.key}',
      child: RemoteImage(
        url: item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl,
        fit: BoxFit.cover,
        fallbackIcon: Icons.slideshow_rounded,
      ),
    );
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.lineStrong),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 34, offset: const Offset(0, 18)),
          BoxShadow(color: colors.accent.withValues(alpha: 0.1), blurRadius: 40, offset: const Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(27),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedScale(
              scale: active && !reduced ? 1.045 : 1.0,
              duration: const Duration(seconds: 7),
              curve: Curves.easeOut,
              child: image,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.25),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.62),
                    const Color(0xF206070A),
                  ],
                  stops: const [0.0, 0.28, 0.62, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (item.voteAverage > 0) ...[
                        RatingPill(value: item.voteAverage),
                        const SizedBox(width: 8),
                      ],
                      MetaTag(label: item.typeLabel),
                      if (item.year.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        MetaTag(label: item.year),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.texts.displayMedium?.copyWith(fontSize: 27, height: 1.08),
                  ),
                  if (item.overview.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Text(
                      item.overview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.texts.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: 0.72), fontSize: 12.5),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      GradientButton(
                        label: 'Details',
                        icon: Icons.play_arrow_rounded,
                        height: 46,
                        onTap: () => openDetails(context, item),
                      ),
                      const SizedBox(width: 12),
                      _WatchlistToggle(item: item),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bookmark button with the reactive spark burst when a title is added.
class _WatchlistToggle extends StatefulWidget {
  const _WatchlistToggle({required this.item});

  final MediaItem item;

  @override
  State<_WatchlistToggle> createState() => _WatchlistToggleState();
}

class _WatchlistToggleState extends State<_WatchlistToggle> {
  int _pulse = 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final saved = context.select<AppState, bool>((app) => app.isInWatchlist(widget.item));
    return SparkBurst(
      trigger: _pulse,
      child: Pressable(
        scale: 0.9,
        onTap: () {
          final added = context.read<AppState>().toggleWatchlist(widget.item);
          if (added) setState(() => _pulse++);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: saved ? colors.accent : colors.surfaceHigh.withValues(alpha: 0.7),
            border: Border.all(color: saved ? Colors.transparent : colors.lineStrong),
          ),
          child: Icon(
            saved ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
            size: 21,
            color: saved ? colors.accentInk : colors.text,
          ),
        ),
      ),
    );
  }
}


/// Entry point for Aurora Pick on Home — a glowing invitation between the
/// spotlight and the rows.
class _AuroraPickBanner extends StatelessWidget {
  const _AuroraPickBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      radius: 22,
      glow: true,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              gradient: colors.accentGradient,
              boxShadow: [BoxShadow(color: colors.accent.withValues(alpha: 0.35), blurRadius: 20, offset: const Offset(0, 8))],
            ),
            child: Icon(Icons.auto_awesome_rounded, color: colors.accentInk, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Aurora Pick', style: context.texts.titleMedium?.copyWith(fontSize: 14.5)),
                const SizedBox(height: 2),
                Text('Can’t decide? It chooses one great title for tonight.', style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.accent.withValues(alpha: 0.14),
              border: Border.all(color: colors.accent.withValues(alpha: 0.32)),
            ),
            child: Icon(Icons.arrow_forward_rounded, color: colors.accent, size: 18),
          ),
        ],
      ),
    );
  }
}
