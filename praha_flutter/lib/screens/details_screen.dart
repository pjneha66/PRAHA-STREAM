import 'dart:convert';
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/media_item.dart';
import '../navigation.dart';
import '../services/app_state.dart';
import '../services/books_extra_service.dart';
import '../services/moctale_service.dart';
import '../services/network_tools_service.dart';
import '../services/tmdb_client.dart';
import '../services/ui_bridge.dart';
import '../theme/praha_theme.dart';
import '../widgets/anime_discussion.dart';
import '../widgets/aurora_background.dart';
import '../widgets/glass.dart';
import '../widgets/poster_card.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import '../widgets/watchlist_button.dart';
import 'person_screen.dart';
import 'stream_sheet.dart';

/// Details: a collapsing backdrop, metadata, trailer link, season/episode
/// browser with per-episode ratings and air dates, cast and similar titles.
class DetailsScreen extends StatefulWidget {
  const DetailsScreen({super.key, required this.initial});

  final MediaItem initial;

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  late MediaItem _item = widget.initial;
  List<CastMember> _cast = const [];
  List<MediaItem> _similar = const [];
  List<SeasonSummary> _seasons = const [];
  String? _trailerKey;
  bool _loading = true;
  String? _error;
  bool _overviewExpanded = false;

  int? _selectedSeason;
  List<Episode> _episodes = const [];
  bool _episodesLoading = false;
  String? _episodesError;
  int _seasonToken = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final tmdb = app.tmdb;
    final imdx = app.settings.imdxEnabled
        ? ImdxSettings(enabled: true, baseUrl: app.settings.imdxBaseUrl, apiKey: app.settings.imdxApiKey)
        : null;
    if (tmdb == null) {
      if (imdx != null && ((_item.imdbId ?? '').isNotEmpty || _item.source == 'imdx')) {
        if (mounted) {
          setState(() {
            _loading = true;
            _error = null;
          });
        }
        var enriched = _item;
        try {
          enriched = await BooksExtraService.imdxEnrich(_item, imdx);
        } catch (_) {
          // The title stays as listed.
        }
        if (!mounted) return;
        setState(() {
          _item = enriched;
          _loading = false;
        });
        return;
      }
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final details = await tmdb.details(_item);
      var loadedItem = details.item;
      if (imdx != null && (loadedItem.imdbId ?? '').isNotEmpty) {
        try {
          loadedItem = await BooksExtraService.imdxEnrich(loadedItem, imdx);
        } catch (_) {
          // TMDB's answer stands when IMDx is unreachable.
        }
      }
      if (!mounted) return;
      setState(() {
        _item = loadedItem;
        _cast = details.cast;
        _similar = details.similar;
        _seasons = details.seasons;
        _trailerKey = details.trailerKey;
        _loading = false;
      });
      if (details.seasons.isNotEmpty) {
        await _selectSeason(details.seasons.first.seasonNumber);
      }
    } on TmdbException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Details could not be loaded.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _selectSeason(int seasonNumber) async {
    final tmdb = context.read<AppState>().tmdb;
    if (tmdb == null) return;
    final token = ++_seasonToken;
    setState(() {
      _selectedSeason = seasonNumber;
      _episodesLoading = true;
      _episodesError = null;
      _episodes = const [];
    });
    try {
      final episodes = await tmdb.episodes(_item.id, seasonNumber);
      if (!mounted || token != _seasonToken) return;
      setState(() {
        _episodes = episodes;
        _episodesLoading = false;
      });
    } on TmdbException catch (error) {
      if (!mounted || token != _seasonToken) return;
      setState(() {
        _episodesError = error.message;
        _episodesLoading = false;
      });
    } catch (_) {
      if (!mounted || token != _seasonToken) return;
      setState(() {
        _episodesError = 'Episodes could not be loaded.';
        _episodesLoading = false;
      });
    }
  }

  void _openStreams({int? season, int? episode}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StreamSheet(media: _item, season: season, episode: episode),
    );
  }

  void _openTrailer() {
    final key = _trailerKey;
    if (key == null) return;
    launchUrl(Uri.parse('https://www.youtube.com/watch?v=$key'), mode: LaunchMode.externalApplication);
  }

  String _episodeLabel(int season, int episode) => 'S$season · E$episode';

  Future<void> _playEpisode(Episode episode) async {
    _openStreams(season: episode.seasonNumber, episode: episode.episodeNumber);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final item = _item;
    final topInset = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: colors.bg,
      body: Stack(
        children: [
          const Positioned.fill(child: AuroraBackground()),
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverAppBar(
                expandedHeight: 390,
                pinned: true,
                stretch: true,
                backgroundColor: colors.bg.withValues(alpha: 0.94),
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                leadingWidth: 66,
                leading: Padding(
                  padding: EdgeInsets.only(left: 14, top: topInset > 0 ? 0 : 4),
                  child: Center(
                    child: GlassIconButton(
                      icon: Icons.arrow_back_rounded,
                      onTap: () => Navigator.of(context).maybePop(),
                      tooltip: 'Back',
                    ),
                  ),
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: Center(child: WatchlistButton(item: item, size: 44)),
                  ),
                ],
                flexibleSpace: LayoutBuilder(
                  builder: (context, constraints) {
                    final maxExtent = 390.0;
                    final minExtent = kToolbarHeight + topInset;
                    final range = (maxExtent - minExtent).clamp(1.0, double.infinity);
                    final collapsed = ((maxExtent - constraints.maxHeight) / range).clamp(0.0, 1.0);
                    return FlexibleSpaceBar(
                      collapseMode: CollapseMode.parallax,
                      titlePadding: const EdgeInsets.only(left: 72, bottom: 15, right: 64),
                      title: Opacity(
                        opacity: collapsed,
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.texts.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                      ),
                      background: _HeaderBackdrop(item: item),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 18, PrahaSpace.pageH, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title, style: context.texts.displayMedium?.copyWith(fontSize: 28)),
                      if (item.tagline != null && item.tagline!.trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          item.tagline!.trim(),
                          style: context.texts.bodyMedium?.copyWith(
                            color: colors.muted,
                            fontStyle: FontStyle.italic,
                            fontSize: 13,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (item.voteAverage > 0) RatingPill(value: item.voteAverage),
                          if (item.year.isNotEmpty) MetaTag(label: item.year),
                          if (item.runtimeLabel.isNotEmpty) MetaTag(label: item.runtimeLabel),
                          if (item.type == MediaType.tv && (item.numberOfSeasons ?? _seasons.length) > 0)
                            MetaTag(label: '${item.numberOfSeasons ?? _seasons.length} season${(item.numberOfSeasons ?? _seasons.length) == 1 ? '' : 's'}'),
                          MetaTag(label: item.typeLabel),
                          if ((item.status ?? '').isNotEmpty) MetaTag(label: item.status!),
                        ],
                      ),
                      if (item.genres.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: [for (final genre in item.genres) AuroraChip(label: genre, selected: false, onTap: null)],
                        ),
                      ],
                      _MoctaleCard(title: item.title, year: item.year, type: item.type == MediaType.tv ? 'series' : 'movie'),
                      const SizedBox(height: 12),
                      AnimeDiscussionSection(
                        key: ValueKey('discussion:${item.key}'),
                        item: item,
                        totalEpisodes: (item.anime?['episodeCount'] as num?)?.toInt() ?? 0,
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: GradientButton(
                              label: item.type == MediaType.tv ? 'Watch a season' : 'Watch now',
                              icon: Icons.play_arrow_rounded,
                              expand: true,
                              onTap: () => _openStreams(),
                            ),
                          ),
                          if (_trailerKey != null) ...[
                            const SizedBox(width: 10),
                            GlassIconButton(
                              icon: Icons.movie_filter_rounded,
                              size: 52,
                              iconSize: 22,
                              tooltip: 'Play trailer',
                              onTap: _openTrailer,
                            ),
                          ],
                        ],
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        GlassCard(
                          padding: const EdgeInsets.all(12),
                          radius: 16,
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded, size: 18, color: colors.danger),
                              const SizedBox(width: 8),
                              Expanded(child: Text(_error!, style: context.texts.bodySmall)),
                              Pressable(
                                onTap: _load,
                                child: Text('Retry', style: context.texts.labelMedium?.copyWith(color: colors.accent)),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (item.overview.trim().isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text('Storyline', style: context.texts.titleMedium),
                        const SizedBox(height: 8),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: Text(
                            item.overview.trim(),
                            maxLines: _overviewExpanded ? null : 4,
                            overflow: _overviewExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
                            style: context.texts.bodyMedium?.copyWith(height: 1.55),
                          ),
                        ),
                        if (item.overview.trim().length > 200)
                          Pressable(
                            onTap: () => setState(() => _overviewExpanded = !_overviewExpanded),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                _overviewExpanded ? 'Show less' : 'Read more',
                                style: context.texts.labelMedium?.copyWith(color: colors.accent, fontSize: 12.5),
                              ),
                            ),
                          ),
                      ],
                      if (_loading) ...[
                        const SizedBox(height: 8),
                        const ShimmerBox(height: 96, radius: 20),
                      ],
                      if (_seasons.isNotEmpty) ..._buildEpisodesSection(context, colors),
                      if (_cast.isNotEmpty) ..._buildCastSection(context, colors),
                      if (_similar.isNotEmpty) ..._buildSimilarSection(context),
                      const SizedBox(height: 130),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildEpisodesSection(BuildContext context, PrahaColors colors) {
    return [
      const SizedBox(height: 18),
      Row(
        children: [
          Text('Episodes', style: context.texts.titleLarge),
          const SizedBox(width: 8),
          if (_loading) const ShimmerBox(width: 42, height: 12, radius: 6),
        ],
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 38,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _seasons.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final season = _seasons[index];
            return AuroraChip(
              label: season.name,
              selected: _selectedSeason == season.seasonNumber,
              onTap: () => _selectSeason(season.seasonNumber),
            );
          },
        ),
      ),
      const SizedBox(height: 12),
      if (_episodesLoading)
        Column(
          children: const [
            ShimmerBox(height: 84, radius: 20),
            SizedBox(height: 10),
            ShimmerBox(height: 84, radius: 20),
            SizedBox(height: 10),
            ShimmerBox(height: 84, radius: 20),
          ],
        )
      else if (_episodesError != null)
        GlassCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          child: Row(
            children: [
              Expanded(child: Text(_episodesError!, style: context.texts.bodySmall)),
              Pressable(
                onTap: () => _selectedSeason != null ? _selectSeason(_selectedSeason!) : null,
                child: Text('Retry', style: context.texts.labelMedium?.copyWith(color: colors.accent)),
              ),
            ],
          ),
        )
      else if (_episodes.isEmpty)
        Text('No episodes listed for this season.', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim))
      else
        Column(
          children: [
            for (var i = 0; i < _episodes.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Reveal(
                  index: i > 8 ? 8 : i,
                  offsetY: 12,
                  child: _EpisodeTile(
                    episode: _episodes[i],
                    label: _episodeLabel(_episodes[i].seasonNumber, _episodes[i].episodeNumber),
                    onTap: () => _playEpisode(_episodes[i]),
                  ),
                ),
              ),
          ],
        ),
    ];
  }

  List<Widget> _buildCastSection(BuildContext context, PrahaColors colors) {
    return [
      const SizedBox(height: 18),
      Text('Cast', style: context.texts.titleLarge),
      const SizedBox(height: 12),
      SizedBox(
        height: 152,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _cast.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, index) {
            final member = _cast[index];
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: member.personId == null
                  ? null
                  : () => Navigator.of(context).push(prahaRoute(PersonScreen(personId: member.personId!, name: member.name))),
              child: SizedBox(
              width: 76,
              child: Column(
                children: [
                  ClipOval(
                    child: SizedBox(
                      width: 62,
                      height: 62,
                      child: RemoteImage(
                        url: member.profileUrl,
                        fallbackIcon: Icons.person_rounded,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    member.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.texts.labelSmall?.copyWith(color: colors.text, fontSize: 10.8, fontWeight: FontWeight.w700, height: 1.25),
                  ),
                  if (member.character.isNotEmpty)
                    Text(
                      member.character,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 9.5, fontWeight: FontWeight.w500),
                    ),
                ],
              ),
            ),
            );
          },
        ),
      ),
    ];
  }

  List<Widget> _buildSimilarSection(BuildContext context) {
    return [
      const SizedBox(height: 20),
      Text('More like this', style: context.texts.titleLarge),
      const SizedBox(height: 12),
      SizedBox(
        height: 250,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          itemCount: _similar.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, index) {
            final item = _similar[index];
            return PosterCard(
              item: item,
              width: 126,
              heroTag: 'poster-${item.key}',
              revealIndex: index > 8 ? 8 : index,
              onTap: () => Navigator.of(context).push(
                PageRouteBuilder(
                  transitionDuration: const Duration(milliseconds: 380),
                  pageBuilder: (_, _, _) => DetailsScreen(initial: item),
                  transitionsBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
                ),
              ),
            );
          },
        ),
      ),
    ];
  }
}

class _HeaderBackdrop extends StatelessWidget {
  const _HeaderBackdrop({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Stack(
      fit: StackFit.expand,
      children: [
        Hero(
          tag: 'poster-${item.key}',
          child: RemoteImage(
            url: item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl,
            fit: BoxFit.cover,
            fallbackIcon: Icons.slideshow_rounded,
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.5),
                Colors.transparent,
                Colors.black.withValues(alpha: 0.35),
                colors.bg,
              ],
              stops: const [0.0, 0.3, 0.72, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({required this.episode, required this.label, required this.onTap});

  final Episode episode;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final meta = <String>[
      label,
      if ((episode.airDate ?? '').isNotEmpty) episode.airDate!,
      if (episode.runtimeLabel.isNotEmpty) episode.runtimeLabel,
    ].join(' · ');
    return GlassCard(
      padding: const EdgeInsets.all(10),
      radius: 20,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 112,
              height: 64,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RemoteImage(url: episode.stillUrl, fallbackIcon: Icons.tv_rounded),
                  const Center(child: Icon(Icons.play_circle_outline_rounded, color: Colors.white70, size: 26)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        episode.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.texts.titleSmall?.copyWith(fontSize: 13, height: 1.25),
                      ),
                    ),
                    if (episode.voteAverage > 0) ...[
                      const SizedBox(width: 6),
                      RatingPill(value: episode.voteAverage, compact: true),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
                if (episode.overview.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    episode.overview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.texts.bodySmall?.copyWith(fontSize: 11.2, color: colors.muted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}


/// The Moctale community meter for a title, fetched through the PRAHA relay.
class _MoctaleCard extends StatefulWidget {
  const _MoctaleCard({required this.title, required this.year, required this.type});
  final String title;
  final String year;
  final String type;

  @override
  State<_MoctaleCard> createState() => _MoctaleCardState();
}

class _MoctaleCardState extends State<_MoctaleCard> {
  MoctaleResult? _result;
  bool _loadingPage = false;
  bool _pageRequested = false;

  bool get _isAndroid => Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    UiBridge.ensureHandler();
    MoctaleService.fetch(title: widget.title, year: widget.year, type: widget.type).then((value) {
      if (!mounted || value == null) return;
      setState(() => _result = value);
      _requestNativeMeter(value);
    });
  }

  @override
  void dispose() {
    final result = _result;
    if (UiBridge.onMoctaleMeter == _onNativeMeter) UiBridge.onMoctaleMeter = null;
    if (result != null && _isAndroid) NetworkToolsService.cancelMoctaleMeter(result.url);
    super.dispose();
  }

  void _onNativeMeter(String raw) {
    final result = _result;
    if (!mounted || result == null) return;
    try {
      final parsed = MoctaleService.parse(jsonDecode(raw));
      if (parsed == null || parsed.url != result.url) return;
      setState(() {
        _result = parsed;
        _loadingPage = false;
      });
    } catch (_) {
      // A malformed answer leaves the card on its relay result.
    }
  }

  /// When the relay has no live values, Android reads them from the real
  /// Moctale page in a hidden WebView.
  void _requestNativeMeter(MoctaleResult result) {
    if (!_isAndroid || _pageRequested || result.buckets.isNotEmpty || result.url.isEmpty) return;
    _pageRequested = true;
    UiBridge.onMoctaleMeter = _onNativeMeter;
    setState(() => _loadingPage = true);
    Future<void>.delayed(const Duration(seconds: 11), () {
      if (mounted && _loadingPage) setState(() => _loadingPage = false);
    });
    NetworkToolsService.loadMoctaleMeter(result.url).then((started) {
      if (mounted && !started) setState(() => _loadingPage = false);
    });
  }

  Future<void> _openMoctale(String url) async {
    if (_isAndroid) {
      final opened = await NetworkToolsService.openProtectedEmbed(url);
      if (opened) return;
    }
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    if (result == null) return const SizedBox.shrink();
    final colors = context.praha;
    final hasBuckets = result.buckets.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GlassCard(
        padding: const EdgeInsets.all(12),
        radius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.speed_rounded, size: 15, color: colors.accent),
                const SizedBox(width: 6),
                Text('Moctale meter', style: context.texts.labelMedium?.copyWith(fontSize: 11.5)),
                const Spacer(),
                if (result.score != null) RatingPill(value: result.score! / 10, compact: true),
                if (hasBuckets) ...[
                  const SizedBox(width: 6),
                  Pressable(
                    onTap: () => _openMoctale(result.url),
                    child: Text('Moctale', style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 10.5)),
                  ),
                ],
              ],
            ),
            if (hasBuckets) ...[
              const SizedBox(height: 8),
              for (final bucket in result.buckets)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    children: [
                      SizedBox(width: 74, child: Text(bucket.label, style: context.texts.bodySmall?.copyWith(fontSize: 10.5))),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(value: (bucket.percent / 100).clamp(0.0, 1.0), minHeight: 5, backgroundColor: colors.surfaceHigh, color: colors.accent),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(width: 34, child: Text('${bucket.percent.round()}%', textAlign: TextAlign.right, style: context.texts.bodySmall?.copyWith(fontSize: 10.5, color: colors.muted))),
                    ],
                  ),
                ),
            ] else ...[
              const SizedBox(height: 6),
              Text(
                _loadingPage ? 'Loading live Meter…' : (_isAndroid ? 'Open Moctale if the site asks you to sign in.' : 'Live Meter unavailable.'),
                style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11),
              ),
              const SizedBox(height: 8),
              GradientButton(
                label: 'Open Moctale',
                icon: Icons.open_in_new_rounded,
                height: 36,
                muted: true,
                onTap: () => _openMoctale(result.url),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
