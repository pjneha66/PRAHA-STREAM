import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../navigation.dart';
import '../services/anime_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'anime_detail_screen.dart';

/// Anime — AniList's public catalog: trending, popular and title search, with
/// an AniList detail page that opens the stream sheet through Cinemeta's IMDb
/// mapping.
class AnimeScreen extends StatefulWidget {
  const AnimeScreen({super.key});

  @override
  State<AnimeScreen> createState() => _AnimeScreenState();
}

class _AnimeScreenState extends State<AnimeScreen> {
  final AnimeService _service = AnimeService();
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  List<AnimeItem> _items = const [];
  bool _loading = true;
  bool _popular = false;
  String? _error;
  String _query = '';
  int _token = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _service.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = ++_token;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = _query.isEmpty
          ? (_popular ? await _service.popular() : await _service.trending())
          : await _service.search(_query);
      if (!mounted || token != _token) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = error is AnimeException ? error.message : 'AniList could not be reached.';
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      _query = _search.text.trim();
      _load();
    });
    setState(() {});
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    _query = '';
    _load();
  }

  void _setMode({required bool popular}) {
    if (_popular == popular) return;
    setState(() => _popular = popular);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset > 0 ? 8 : 14, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Anime', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text('AniList catalog · streams from your addons', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 0),
              child: Container(
                decoration: BoxDecoration(
                  color: colors.surface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.line),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    Icon(Icons.search_rounded, size: 19, color: colors.mutedDim),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _search,
                        onChanged: _onSearchChanged,
                        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Search anime by title',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                      ),
                    ),
                    if (_search.text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GlassIconButton(icon: Icons.close_rounded, size: 30, iconSize: 15, onTap: _clearSearch),
                      )
                    else
                      const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
              child: Row(
                children: [
                  AuroraChip(label: 'Trending', icon: Icons.trending_up_rounded, selected: !_popular, onTap: () => _setMode(popular: false)),
                  const SizedBox(width: 8),
                  AuroraChip(label: 'Popular', icon: Icons.local_fire_department_rounded, selected: _popular, onTap: () => _setMode(popular: true)),
                ],
              ),
            ),
            Expanded(child: _buildBody(context, colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, PrahaColors colors) {
    if (_loading && _items.isEmpty) {
      return const Padding(padding: EdgeInsets.only(top: 10), child: SkeletonGrid(count: 9));
    }
    if (_error != null && _items.isEmpty) {
      return EmptyState(
        icon: Icons.animation_rounded,
        title: 'AniList couldn’t load',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
      );
    }
    if (_items.isEmpty) {
      return EmptyState(
        icon: Icons.animation_rounded,
        title: _query.isEmpty ? 'No anime here' : 'No anime matches “$_query”',
        message: _query.isEmpty ? 'Try another tab.' : 'Try the romaji or English title.',
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 34),
      gridDelegate: posterGridDelegate,
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final anime = _items[index];
        return Reveal(
          index: index > 10 ? 10 : index,
          offsetY: 12,
          child: _AnimeCard(anime: anime),
        );
      },
    );
  }
}

class _AnimeCard extends StatelessWidget {
  const _AnimeCard({required this.anime});

  final AnimeItem anime;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Pressable(
      scale: 0.95,
      onTap: () => Navigator.of(context).push(prahaRoute(AnimeDetailScreen(anime: anime, service: null))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.line),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 20, offset: const Offset(0, 10))],
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RemoteImage(url: anime.coverUrl ?? '', radius: BorderRadius.circular(17), fallbackIcon: Icons.animation_rounded),
                  if (anime.rating > 0)
                    Positioned(left: 8, top: 8, child: RatingPill(value: anime.rating, compact: true)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(anime.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.4, height: 1.25)),
          const SizedBox(height: 2),
          Text(
            [
              if ((anime.format ?? '').isNotEmpty) anime.isMovie ? 'Movie' : anime.format!,
              if (anime.episodes != null && !anime.isMovie) '${anime.episodes} ep',
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.3),
          ),
        ],
      ),
    );
  }
}
