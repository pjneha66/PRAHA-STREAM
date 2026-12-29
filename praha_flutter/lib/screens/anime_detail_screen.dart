import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/media_item.dart';
import '../services/anime_core_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/anime_discussion.dart';
import '../widgets/aurora_background.dart';
import '../widgets/glass.dart';
import '../widgets/poster_card.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';
import 'stream_sheet.dart';

/// One AniCore anime: banner, ids, genres and the storyline, its episode
/// guide (each episode opens the stream sheet), cast, recommendations and the
/// Anikura episode discussion.
class AnimeDetailScreen extends StatefulWidget {
  const AnimeDetailScreen({super.key, required this.item});

  final MediaItem item;

  @override
  State<AnimeDetailScreen> createState() => _AnimeDetailScreenState();
}

class _AnimeDetailScreenState extends State<AnimeDetailScreen> {
  AnimeCoreDetail? _detail;
  bool _loading = true;
  bool _busy = false;
  bool _expanded = false;
  String? _error;
  int _season = 1;

  MediaItem get _item => _detail?.item ?? widget.item;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await AnimeCoreService.enrich(widget.item);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        if (detail.seasons.isNotEmpty) _season = detail.seasons.first.seasonNumber;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  MediaItem _streamItem() {
    final item = _item;
    return MediaItem(
      id: item.id,
      type: item.type,
      title: item.title,
      overview: item.overview,
      posterUrlOverride: item.posterUrl,
      backdropUrlOverride: item.backdropUrl,
      releaseDate: item.releaseDate,
      voteAverage: item.voteAverage,
      genres: item.genres,
      runtime: item.runtime,
      imdbId: item.imdbId,
      streamTypeOverride: item.type == MediaType.movie ? 'movie' : 'series',
      anime: item.anime,
    );
  }

  Future<void> _watch({int? season, int? episode}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final media = _streamItem();
    final isSeries = media.type == MediaType.tv;
    if (!mounted) return;
    setState(() => _busy = false);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StreamSheet(
        media: media,
        season: isSeries ? (season ?? 1) : null,
        episode: isSeries ? (episode ?? 1) : null,
      ),
    );
  }

  Future<void> _openUrl(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  String? get _anilistId => '${_item.anime?['anilistId'] ?? ''}'.isEmpty ? null : '${_item.anime?['anilistId']}';
  String? get _malId => '${_item.anime?['malId'] ?? ''}'.isEmpty ? null : '${_item.anime?['malId']}';
  String? get _animeSlug => _item.anime?['slug']?.toString();

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final item = _item;
    final detail = _detail;
    final episodes = detail?.episodes ?? const <AnimeEpisodeInfo>[];
    final seasons = detail?.seasons ?? const <AnimeSeasonInfo>[];
    final seasonEpisodes = episodes.where((ep) => ep.season == _season).toList();
    final meta = [
      item.type == MediaType.movie ? 'Movie' : 'Series',
      if (item.year.isNotEmpty) item.year,
      ...((item.anime?['studios'] as List?) ?? const []).take(2).map((studio) => '$studio'),
      if (episodes.isNotEmpty) '${episodes.length} episodes',
    ].join(' · ');

    return Scaffold(
      backgroundColor: colors.bg,
      body: Stack(
        children: [
          const Positioned.fill(child: AuroraBackground()),
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 300,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RemoteImage(url: (item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl), fit: BoxFit.cover, fallbackIcon: Icons.animation_rounded),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.black.withValues(alpha: 0.45), Colors.transparent, colors.bg],
                            stops: const [0.0, 0.45, 1.0],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 14,
                        right: 14,
                        top: topInset > 0 ? topInset + 4 : 12,
                        child: Row(
                          children: [
                            GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                            const Spacer(),
                            if (_anilistId != null)
                              GlassIconButton(
                                icon: Icons.open_in_new_rounded,
                                onTap: () => _openUrl('https://anilist.co/anime/$_anilistId'),
                                tooltip: 'View on AniList',
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              width: 96,
                              height: 144,
                              child: RemoteImage(url: item.posterUrl, fallbackIcon: Icons.animation_rounded),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.title, style: context.texts.headlineMedium?.copyWith(fontSize: 21, height: 1.2)),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (item.voteAverage > 0) RatingPill(value: item.voteAverage),
                                    if (meta.isNotEmpty) MetaTag(label: meta),
                                  ],
                                ),
                                if (item.genres.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [for (final genre in item.genres.take(6)) MetaTag(label: genre)],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (_animeSlug != null) MetaTag(label: 'AniCore $_animeSlug'),
                          if (_item.imdbId != null && _item.imdbId!.isNotEmpty) MetaTag(label: 'IMDb ${_item.imdbId}'),
                          if (_malId != null) MetaTag(label: 'MAL $_malId'),
                          if (_anilistId != null) MetaTag(label: 'AniList $_anilistId'),
                        ],
                      ),
                      const SizedBox(height: 16),
                      GradientButton(
                        label: 'Watch · find sources',
                        icon: Icons.play_arrow_rounded,
                        expand: true,
                        busy: _busy,
                        onTap: _busy ? null : () => _watch(),
                      ),
                      if (_loading) ...[
                        const SizedBox(height: 14),
                        const ShimmerBox(height: 80, radius: 18),
                      ],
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
                            ],
                          ),
                        ),
                      ],
                      if (item.overview.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Text('Storyline', style: context.texts.titleMedium),
                        const SizedBox(height: 8),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: Text(
                            item.overview,
                            maxLines: _expanded ? null : 6,
                            overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                            style: context.texts.bodyMedium?.copyWith(height: 1.55),
                          ),
                        ),
                        if (item.overview.length > 320)
                          GestureDetector(
                            onTap: () => setState(() => _expanded = !_expanded),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                _expanded ? 'Show less' : 'Read more',
                                style: context.texts.labelMedium?.copyWith(color: colors.accent, fontSize: 12.5),
                              ),
                            ),
                          ),
                      ],
                      const SizedBox(height: 16),
                      AnimeDiscussionSection(item: item, totalEpisodes: episodes.length),
                      if ((detail?.cast ?? const <AnimeCastMember>[]).isNotEmpty) ...[
                        const SizedBox(height: 22),
                        Text('Characters & voice cast', style: context.texts.titleMedium),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 150,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: detail!.cast.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 10),
                            itemBuilder: (context, index) {
                              final member = detail.cast[index];
                              return SizedBox(
                                width: 84,
                                child: Column(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: SizedBox(
                                        width: 70,
                                        height: 92,
                                        child: RemoteImage(url: member.imageUrl ?? '', fallbackIcon: Icons.person_rounded, fit: BoxFit.cover),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(member.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(fontSize: 10.5)),
                                    Text(member.character, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 9.5)),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (seasons.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 20, PrahaSpace.pageH, 0),
                    child: Row(
                      children: [
                        Text('Episodes', style: context.texts.titleMedium),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final season in seasons) ...[
                                  AuroraChip(
                                    label: 'S${season.seasonNumber}',
                                    selected: _season == season.seasonNumber,
                                    onTap: () => setState(() => _season = season.seasonNumber),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                  sliver: SliverList.builder(
                    itemCount: seasonEpisodes.length,
                    itemBuilder: (context, index) {
                      final episode = seasonEpisodes[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: GlassCard(
                          padding: const EdgeInsets.all(10),
                          radius: 16,
                          onTap: () => _watch(season: episode.season, episode: episode.episode),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: SizedBox(
                                  width: 74,
                                  height: 44,
                                  child: RemoteImage(url: episode.still ?? '', fallbackIcon: Icons.tv_rounded),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'E${episode.episode} · ${episode.title}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.texts.titleSmall?.copyWith(fontSize: 12.5),
                                    ),
                                    if ((episode.airDate ?? '').isNotEmpty || episode.runtime != null)
                                      Text(
                                        [episode.airDate ?? '', if (episode.runtime != null) '${episode.runtime}m'].where((part) => part.isNotEmpty).join(' · '),
                                        style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10),
                                      ),
                                  ],
                                ),
                              ),
                              Icon(Icons.play_arrow_rounded, size: 20, color: colors.accent),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if ((detail?.recommendations ?? const <MediaItem>[]).isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 20, bottom: 30),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                          child: Text('You may also like', style: context.texts.titleMedium),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 214,
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                            scrollDirection: Axis.horizontal,
                            itemCount: detail!.recommendations.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 10),
                            itemBuilder: (context, index) => PosterCard(
                              item: detail.recommendations[index],
                              width: 118,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(builder: (_) => AnimeDetailScreen(item: detail.recommendations[index])),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                const SliverToBoxAdapter(child: SizedBox(height: 30)),
            ],
          ),
        ],
      ),
    );
  }
}
