import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/media_item.dart';
import '../services/anime_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/aurora_background.dart';
import '../widgets/glass.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';
import 'stream_sheet.dart';

/// One AniList anime: banner, meta, genres and the storyline, plus Watch —
/// which resolves the title to an IMDb id through Cinemeta and opens the
/// stream sheet with whatever addons are installed.
class AnimeDetailScreen extends StatefulWidget {
  const AnimeDetailScreen({super.key, required this.anime, this.service});

  final AnimeItem anime;
  final AnimeService? service;

  @override
  State<AnimeDetailScreen> createState() => _AnimeDetailScreenState();
}

class _AnimeDetailScreenState extends State<AnimeDetailScreen> {
  late final AnimeService _service = widget.service ?? AnimeService();
  late AnimeItem _anime = widget.anime;
  bool _loading = false;
  bool _busy = false;
  bool _expanded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.service == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadDetails();
      });
    }
  }

  @override
  void dispose() {
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  Future<void> _loadDetails() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final full = await _service.detail(_anime.id);
      if (!mounted) return;
      setState(() {
        if (full != null) _anime = full;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is AnimeException ? error.message : 'AniList details could not be loaded.';
      });
    }
  }

  Future<void> _watch() async {
    if (_busy) return;
    setState(() => _busy = true);
    final anime = _anime;
    String? imdbId;
    try {
      imdbId = await _service.cinemetaIdFor(anime.title, year: anime.year, preferMovie: anime.isMovie);
    } catch (_) {
      imdbId = null;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final media = MediaItem(
      id: anime.id,
      type: anime.isMovie ? MediaType.movie : MediaType.tv,
      title: anime.title,
      overview: anime.description,
      posterUrlOverride: anime.coverUrl,
      backdropUrlOverride: anime.bannerUrl,
      voteAverage: anime.rating,
      genres: anime.genres,
      stremioIdOverride: imdbId ?? 'anilist:${anime.id}',
      streamTypeOverride: anime.isMovie ? 'movie' : 'series',
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StreamSheet(media: media),
    );
  }

  Future<void> _openAniList() async {
    await launchUrl(Uri.parse('https://anilist.co/anime/${_anime.id}'), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final anime = _anime;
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
                      RemoteImage(
                        url: (anime.bannerUrl ?? anime.coverUrl) ?? '',
                        fit: BoxFit.cover,
                        fallbackIcon: Icons.animation_rounded,
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.45),
                              Colors.transparent,
                              colors.bg,
                            ],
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
                            GlassIconButton(icon: Icons.open_in_new_rounded, onTap: _openAniList, tooltip: 'View on AniList'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 0),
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
                              child: RemoteImage(url: anime.coverUrl ?? '', fallbackIcon: Icons.animation_rounded),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(anime.title, style: context.texts.headlineMedium?.copyWith(fontSize: 21, height: 1.2)),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (anime.rating > 0) RatingPill(value: anime.rating),
                                    if (anime.metaLabel.isNotEmpty) MetaTag(label: anime.metaLabel),
                                  ],
                                ),
                                if (anime.genres.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [for (final genre in anime.genres.take(6)) MetaTag(label: genre)],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      GradientButton(
                        label: 'Watch · find sources',
                        icon: Icons.play_arrow_rounded,
                        expand: true,
                        busy: _busy,
                        onTap: _busy ? null : _watch,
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
                      if (anime.description.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Text('Storyline', style: context.texts.titleMedium),
                        const SizedBox(height: 8),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: Text(
                            anime.description,
                            maxLines: _expanded ? null : 6,
                            overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                            style: context.texts.bodyMedium?.copyWith(height: 1.55),
                          ),
                        ),
                        if (anime.description.length > 320)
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
                      const SizedBox(height: 30),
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
}
