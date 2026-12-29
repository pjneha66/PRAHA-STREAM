import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/media_item.dart';
import '../navigation.dart';
import '../services/anime_core_service.dart';
import '../services/app_state.dart';
import '../services/books_extra_service.dart';
import '../services/eco_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/poster_card.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'anime_detail_screen.dart';
import 'ecosystems_screen.dart';

const List<({String id, String label})> _formats = [
  (id: 'ALL', label: 'All'),
  (id: 'TV', label: 'TV'),
  (id: 'MOVIE', label: 'Movies'),
  (id: 'OVA', label: 'OVA'),
  (id: 'ONA', label: 'ONA'),
  (id: 'SPECIAL', label: 'Special'),
  (id: 'MUSIC', label: 'Music'),
];

const List<({String id, String label})> _sorts = [
  (id: 'trending', label: 'Trending'),
  (id: 'popularity', label: 'Popularity'),
  (id: 'score', label: 'Score'),
  (id: 'newest', label: 'Newest'),
];

const List<({int value, String label})> _minScores = [
  (value: 0, label: 'Any score'),
  (value: 70, label: '70+'),
  (value: 80, label: '80+'),
];

const List<String> _genres = [
  'Action', 'Adventure', 'Comedy', 'Drama', 'Fantasy', 'Romance', 'Sci-Fi', 'Slice of Life',
  'Supernatural', 'Mystery', 'Sports', 'Thriller', 'Award Winning', 'Shounen',
];

/// Anime — AniCore's unified Kitsu / TVDB / TMDB / AniList / MAL index:
/// trending, this season, top rated, airing and movies rows, a filterable
/// browse grid, title search (with optional IMDx results) and the installed
/// Zangetsu / AnymeX anime extensions' rows beside them.
class AnimeScreen extends StatefulWidget {
  const AnimeScreen({super.key});

  @override
  State<AnimeScreen> createState() => _AnimeScreenState();
}

class _AnimeScreenState extends State<AnimeScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  Map<String, List<MediaItem>> _rows = const {};
  List<EcoRow> _ecoRows = const [];
  bool _rowsLoading = true;
  String? _rowsError;

  List<MediaItem> _grid = const [];
  int _gridPage = 1;
  bool _gridHasMore = false;
  bool _gridLoading = true;
  bool _gridLoadingMore = false;
  String? _gridError;
  int _gridSeq = 0;

  String _format = 'ALL';
  String _sort = 'trending';
  int _minScore = 0;
  String _genre = 'all';

  List<MediaItem> _searchResults = const [];
  bool _searchLoading = false;
  String? _searchError;
  int _searchSeq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _init();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    await Future.wait([_loadRows(), _loadGrid(1, append: false), _loadEcoRows()]);
  }

  Future<void> _loadRows() async {
    setState(() {
      _rowsLoading = true;
      _rowsError = null;
    });
    final results = await Future.wait([
      AnimeCoreService.trending(perPage: 20).then<List<MediaItem>>((value) => value, onError: (_) => <MediaItem>[]),
      AnimeCoreService.topRated(perPage: 20).then<List<MediaItem>>((value) => value, onError: (_) => <MediaItem>[]),
      AnimeCoreService.thisSeason(perPage: 20).then<List<MediaItem>>((value) => value, onError: (_) => <MediaItem>[]),
      AnimeCoreService.airing(perPage: 20).then<List<MediaItem>>((value) => value, onError: (_) => <MediaItem>[]),
      AnimeCoreService.movies(perPage: 20).then<List<MediaItem>>((value) => value, onError: (_) => <MediaItem>[]),
    ]);
    if (!mounted) return;
    final next = {
      'trending': results[0],
      'topRated': results[1],
      'season': results[2],
      'airing': results[3],
      'movies': results[4],
    };
    setState(() {
      _rows = next;
      _rowsLoading = false;
      if (next.values.every((row) => row.isEmpty)) {
        _rowsError = 'PRAHA could not reach the AniCore index. Check your connection and retry.';
      }
    });
  }

  Future<void> _loadEcoRows() async {
    try {
      final installed = await EcoService.list();
      final extensions = installed
          .where((entry) => entry.enabled && entry.kind == 'anime' && (entry.ecosystem == 'zangetsu' || entry.ecosystem == 'anymex'))
          .toList();
      if (extensions.isEmpty) {
        if (mounted) setState(() => _ecoRows = const []);
        return;
      }
      final loaded = <EcoRow>[];
      for (final extension in extensions) {
        try {
          final rows = await EcoService.browseRows(extension);
          for (final row in rows) {
            if (extension.ecosystem == 'anymex' && row.title != 'Popular') continue;
            loaded.add(EcoRow('${extension.name} · ${row.title}', row.items));
          }
        } catch (_) {
          // A dead extension shows no rows — the other sources keep theirs.
        }
      }
      if (mounted) setState(() => _ecoRows = loaded.where((row) => row.items.isNotEmpty).toList());
    } catch (_) {
      // The ecosystem rows are additive; the AniCore rows stand.
    }
  }

  Future<void> _loadGrid(int page, {required bool append}) async {
    final seq = ++_gridSeq;
    setState(() {
      if (append) {
        _gridLoadingMore = true;
      } else {
        _gridLoading = true;
        _gridError = null;
      }
    });
    try {
      final result = await AnimeCoreService.browse(
        page: page,
        perPage: 24,
        sort: _sort,
        format: _format == 'ALL' ? null : _format,
        minScore: _minScore > 0 ? _minScore : null,
      );
      if (!mounted || seq != _gridSeq) return;
      setState(() {
        _grid = append ? [..._grid, ...result.items] : result.items;
        _gridPage = page;
        _gridHasMore = result.hasMore;
        _gridLoading = false;
        _gridLoadingMore = false;
      });
    } catch (error) {
      if (!mounted || seq != _gridSeq) return;
      setState(() {
        _gridLoading = false;
        _gridLoadingMore = false;
        if (!append) {
          _gridError = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
          _grid = const [];
        }
      });
    }
  }

  List<MediaItem> get _filteredGrid {
    if (_genre == 'all') return _grid;
    return _grid.where((item) => item.genres.any((value) => value.toLowerCase() == _genre.toLowerCase())).toList();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 420), _runSearch);
    setState(() {});
  }

  Future<void> _runSearch() async {
    final term = _search.text.trim();
    final seq = ++_searchSeq;
    if (term.isEmpty) {
      setState(() {
        _searchResults = const [];
        _searchError = null;
        _searchLoading = false;
      });
      return;
    }
    final app = context.read<AppState>();
    setState(() {
      _searchLoading = true;
      _searchError = null;
    });
    List<MediaItem> items = const [];
    try {
      items = (await AnimeCoreService.search(term, page: 1, perPage: 30)).items;
    } catch (error) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchError = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
    if (app.settings.imdxEnabled) {
      try {
        final extra = await BooksExtraService.imdxSearch(
          term,
          ImdxSettings(enabled: true, baseUrl: app.settings.imdxBaseUrl, apiKey: app.settings.imdxApiKey),
        );
        final known = items.map((item) => '${item.title.toLowerCase()}|${item.year}').toSet();
        items = [...items, ...extra.where((entry) => known.add('${entry.title.toLowerCase()}|${entry.year}'))];
      } catch (_) {
        // AniCore results stand when IMDx is unreachable.
      }
    }
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _searchResults = items;
      _searchLoading = false;
    });
  }

  void _open(MediaItem item) {
    Navigator.of(context).push(prahaRoute(AnimeDetailScreen(item: item)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final searching = _search.text.trim().isNotEmpty;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _init,
          child: ListView(
            padding: EdgeInsets.only(top: topInset > 0 ? 8 : 14, bottom: 40),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                child: Row(
                  children: [
                    GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Anime', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                          Text(
                            'AniCore index · Anikura discussions · streams from your sources',
                            style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5),
                          ),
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
                          onChanged: _onQueryChanged,
                          onSubmitted: (_) => _runSearch(),
                          style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: 'Search anime — Japanese, romaji or English title',
                            hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
                            contentPadding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                        ),
                      ),
                      if (_search.text.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GlassIconButton(
                            icon: Icons.close_rounded,
                            size: 30,
                            iconSize: 15,
                            onTap: () {
                              _debounce?.cancel();
                              _search.clear();
                              _runSearch();
                            },
                          ),
                        )
                      else
                        const SizedBox(width: 12),
                    ],
                  ),
                ),
              ),
              if (searching)
                _buildSearch()
              else
                ..._buildBrowse(colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearch() {
    final colors = context.praha;
    if (_searchLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 30),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
      );
    }
    if (_searchError != null && _searchResults.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 24, PrahaSpace.pageH, 0),
        child: Text(_searchError!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
      );
    }
    if (_searchResults.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 24, PrahaSpace.pageH, 0),
        child: Text(
          'Nothing on AniCore matches “${_search.text.trim()}”.',
          style: context.texts.bodySmall?.copyWith(color: colors.muted),
        ),
      );
    }
    return _gridView(_searchResults);
  }

  List<Widget> _buildBrowse(PrahaColors colors) {
    final widgets = <Widget>[];
    if (_rowsLoading && (_rows.isEmpty || _rows.values.every((row) => row.isEmpty))) {
      widgets.add(const Padding(
        padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, 18, PrahaSpace.pageH, 0),
        child: ShimmerBox(height: 190, radius: 22),
      ));
    } else {
      for (final entry in const [
        ('trending', 'Trending on AniCore'),
        ('season', 'This season'),
        ('topRated', 'Top rated'),
        ('airing', 'Airing now'),
        ('movies', 'Movies'),
      ]) {
        final items = _rows[entry.$1] ?? const <MediaItem>[];
        if (items.isEmpty) continue;
        widgets.add(_row(entry.$2, items));
      }
    }
    if (_rowsError != null) {
      widgets.add(Padding(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 0),
        child: Row(
          children: [
            Expanded(child: Text(_rowsError!, style: context.texts.bodySmall?.copyWith(color: colors.danger, fontSize: 11.5))),
            TextButton(onPressed: _loadRows, child: const Text('Retry')),
          ],
        ),
      ));
    }

    widgets.add(Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 42,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
              scrollDirection: Axis.horizontal,
              itemCount: _formats.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final format = _formats[index];
                return AuroraChip(
                  label: format.label,
                  selected: _format == format.id,
                  onTap: () {
                    if (_format == format.id) return;
                    setState(() => _format = format.id);
                    _loadGrid(1, append: false);
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 42,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
              scrollDirection: Axis.horizontal,
              itemCount: _sorts.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final sort = _sorts[index];
                return AuroraChip(
                  label: sort.label,
                  selected: _sort == sort.id,
                  onTap: () {
                    if (_sort == sort.id) return;
                    setState(() => _sort = sort.id);
                    _loadGrid(1, append: false);
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 42,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
              scrollDirection: Axis.horizontal,
              children: [
                for (final score in _minScores) ...[
                  AuroraChip(
                    label: score.label,
                    selected: _minScore == score.value,
                    onTap: () {
                      if (_minScore == score.value) return;
                      setState(() => _minScore = score.value);
                      _loadGrid(1, append: false);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
                for (final genre in _genres) ...[
                  AuroraChip(
                    label: genre,
                    selected: _genre.toLowerCase() == genre.toLowerCase(),
                    onTap: () => setState(() => _genre = _genre.toLowerCase() == genre.toLowerCase() ? 'all' : genre),
                  ),
                  const SizedBox(width: 8),
                ],
                if (_genre != 'all') AuroraChip(label: 'All genres', selected: false, onTap: () => setState(() => _genre = 'all')),
              ],
            ),
          ),
        ],
      ),
    ));

    if (_gridLoading && _grid.isEmpty) {
      widgets.add(const Padding(
        padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, 18, PrahaSpace.pageH, 0),
        child: ShimmerBox(height: 190, radius: 22),
      ));
    } else if (_gridError != null && _grid.isEmpty) {
      widgets.add(Padding(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 0),
        child: Row(
          children: [
            Expanded(child: Text(_gridError!, style: context.texts.bodySmall?.copyWith(color: colors.danger))),
            TextButton(onPressed: () => _loadGrid(1, append: false), child: const Text('Retry')),
          ],
        ),
      ));
    } else {
      widgets.add(_gridView(_filteredGrid));
      if (_gridHasMore) {
        widgets.add(Padding(
          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 4, PrahaSpace.pageH, 0),
          child: GradientButton(
            label: _gridLoadingMore ? 'Loading…' : 'Load more',
            icon: Icons.expand_more_rounded,
            muted: true,
            expand: true,
            height: 44,
            busy: _gridLoadingMore,
            onTap: _gridLoadingMore || _filteredGrid.length > 48 ? null : () => _loadGrid(_gridPage + 1, append: true),
          ),
        ));
      }
    }

    if (_ecoRows.isNotEmpty) {
      for (final row in _ecoRows) {
        widgets.add(_row(row.title, row.items));
      }
    } else {
      widgets.add(Padding(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 18, PrahaSpace.pageH, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Zangetsu and AnymeX anime extensions add their own rows here once installed.',
                style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.2),
              ),
            ),
            TextButton(
              onPressed: () async {
                await Navigator.of(context).push(prahaRoute(const EcosystemsScreen()));
                if (mounted) _loadEcoRows();
              },
              child: const Text('Extensions'),
            ),
          ],
        ),
      ));
    }
    return widgets;
  }

  Widget _row(String title, List<MediaItem> items) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
            child: Text(title, style: context.texts.titleMedium?.copyWith(fontSize: 15.5)),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 214,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) => PosterCard(
                item: items[index],
                width: 118,
                revealIndex: index > 8 ? 8 : index,
                onTap: () => _open(items[index]),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gridView(List<MediaItem> items) {
    if (items.isEmpty) return const SizedBox(height: 12);
    return Padding(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 0),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 14,
          crossAxisSpacing: 10,
          childAspectRatio: 0.56,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) => Reveal(
          index: index > 8 ? 8 : index,
          offsetY: 10,
          child: PosterCard(
            item: items[index],
            onTap: () => _open(items[index]),
          ),
        ),
      ),
    );
  }
}
