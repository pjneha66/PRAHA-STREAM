import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/media_item.dart';
import '../navigation.dart';
import '../services/app_state.dart';
import '../services/books_extra_service.dart';
import '../services/tmdb_client.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/poster_card.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';

/// Discover & search: a live multi-search with type and genre filters, search
/// history, and a trending grid when the box is empty. Each title appears once.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  MediaType? _typeFilter;
  Genre? _genre;
  List<Genre> _genres = const [];
  List<MediaItem> _browse = const [];
  List<MediaItem> _results = const [];

  bool _loading = false;
  String? _error;
  String _lastKey = '\u0000';
  int _requestToken = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final key = context.watch<AppState>().tmdbKey;
    if (key != _lastKey) {
      _lastKey = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onKeyChanged();
      });
    }
  }

  ImdxSettings? _imdxSettings(AppState app) => app.settings.imdxEnabled
      ? ImdxSettings(enabled: true, baseUrl: app.settings.imdxBaseUrl, apiKey: app.settings.imdxApiKey)
      : null;

  Future<void> _onKeyChanged() async {
    final app = context.read<AppState>();
    final tmdb = app.tmdb;
    if (tmdb == null) {
      List<MediaItem> fallback = const [];
      final imdx = _imdxSettings(app);
      if (imdx != null) {
        try {
          fallback = await BooksExtraService.imdxList(imdx);
        } catch (_) {
          fallback = const [];
        }
      }
      if (mounted) {
        setState(() {
          _browse = fallback;
          _results = fallback;
          _genres = const [];
          _error = null;
        });
      }
      return;
    }
    try {
      final results = await Future.wait([
        tmdb.trending(),
        tmdb.genres(MediaType.movie),
        tmdb.genres(MediaType.tv),
      ]);
      final trending = results[0] as List<MediaItem>;
      final movieGenres = results[1] as List<Genre>;
      final tvGenres = results[2] as List<Genre>;
      if (!mounted) return;
      final merged = <int, Genre>{};
      for (final genre in [...movieGenres, ...tvGenres]) {
        merged[genre.id] = genre;
      }
      final genres = merged.values.toList()..sort((a, b) => a.name.compareTo(b.name));
      setState(() {
        _browse = trending;
        _genres = genres;
      });
    } catch (_) {
      // Leave the browse grid empty; the search field still works.
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 380), _run);
    setState(() {}); // clear button + empty-state switch
  }

  Future<void> _run() async {
    final app = context.read<AppState>();
    final tmdb = app.tmdb;
    final imdx = _imdxSettings(app);
    final query = _controller.text.trim();
    final token = ++_requestToken;
    if (tmdb == null && (imdx == null || query.isEmpty)) {
      setState(() {
        _results = _browse;
        _error = null;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      List<MediaItem> items;
      if (query.isNotEmpty) {
        items = tmdb != null ? await tmdb.search(query) : const <MediaItem>[];
        if (imdx != null) {
          try {
            final extra = await BooksExtraService.imdxSearch(query, imdx);
            final known = items.map((item) => '${item.title.toLowerCase()}|${item.year}').toSet();
            items = [
              ...items,
              ...extra.where((entry) => known.add('${entry.title.toLowerCase()}|${entry.year}')),
            ];
          } catch (_) {
            // TMDB results still stand when IMDx is unreachable.
          }
        }
      } else if (tmdb == null && imdx != null) {
        items = _browse.isEmpty ? await BooksExtraService.imdxList(imdx) : _browse;
      } else if (_genre != null) {
        items = await tmdb!.discover(type: _typeFilter ?? MediaType.movie, genreIds: [_genre!.id]);
      } else {
        items = _browse;
      }
      // Local filters keep the grid consistent while typing.
      items = items.where((item) {
        if (_typeFilter != null && item.type != _typeFilter) return false;
        if (_genre != null && item.genreIds.isNotEmpty && !item.genreIds.contains(_genre!.id)) return false;
        return true;
      }).toList();
      if (!mounted || token != _requestToken) return;
      setState(() {
        _results = items;
        _loading = false;
      });
    } on TmdbException catch (error) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _error = 'Search failed. Check your connection and retry.';
        _loading = false;
      });
    }
  }

  void _submit(String value) {
    final term = value.trim();
    if (term.isNotEmpty) context.read<AppState>().addSearchTerm(term);
    _debounce?.cancel();
    _run();
  }

  void _useHistory(String term) {
    _controller.text = term;
    _controller.selection = TextSelection.collapsed(offset: term.length);
    _debounce?.cancel();
    _run();
  }

  void _clearQuery() {
    _controller.clear();
    _debounce?.cancel();
    _run();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final query = _controller.text.trim();
    final showingHistory = query.isEmpty && app.searchHistory.isNotEmpty;
    final showingSuggestions = query.isEmpty && _genre == null;

    Widget body;
    if (!app.hasTmdb) {
      body = const EmptyState(
        icon: Icons.travel_explore_rounded,
        title: 'Connect TMDB to search',
        message: 'Add your free TMDB API key on Home and every search, genre and rating lights up here.',
      );
    } else if (_loading && _results.isEmpty) {
      body = const SkeletonGrid(count: 9);
    } else if (_error != null) {
      body = EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Search couldn’t run',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _run),
      );
    } else {
      final items = showingSuggestions ? _browse : _results;
      if (items.isEmpty) {
        body = EmptyState(
          icon: Icons.search_off_rounded,
          title: query.isEmpty ? 'Nothing here yet' : 'No matches for “$query”',
          message: query.isEmpty
              ? 'Pick a genre or type to explore.'
              : 'Try a shorter title, or switch the filter to All.',
        );
      } else {
        body = GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 4, PrahaSpace.pageH, 120),
          gridDelegate: posterGridDelegate,
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return PosterCard(
              item: item,
              revealIndex: index > 12 ? 12 : index,
              onTap: () {
                if (query.isNotEmpty) context.read<AppState>().addSearchTerm(query);
                openDetails(context, item);
              },
            );
          },
        );
      }
    }

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset + 16, PrahaSpace.pageH, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Discover', style: context.texts.displayLarge?.copyWith(fontSize: 32)),
                const SizedBox(height: 4),
                Text('Find any movie or series across TMDB.', style: context.texts.bodyMedium),
                const SizedBox(height: 18),
                _SearchField(
                  controller: _controller,
                  onChanged: _onQueryChanged,
                  onSubmitted: _submit,
                  onClear: _clearQuery,
                ),
                const SizedBox(height: 14),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                  child: Row(
                    children: [
                      AuroraChip(label: 'All', icon: Icons.apps_rounded, selected: _typeFilter == null, onTap: () {
                        setState(() => _typeFilter = null);
                        _run();
                      }),
                      const SizedBox(width: 8),
                      AuroraChip(label: 'Movies', icon: Icons.movie_rounded, selected: _typeFilter == MediaType.movie, onTap: () {
                        setState(() => _typeFilter = MediaType.movie);
                        _run();
                      }),
                      const SizedBox(width: 8),
                      AuroraChip(label: 'Series', icon: Icons.tv_rounded, selected: _typeFilter == MediaType.tv, onTap: () {
                        setState(() => _typeFilter = MediaType.tv);
                        _run();
                      }),
                    ],
                  ),
                ),
                if (_genres.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                      itemCount: _genres.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return AuroraChip(
                            label: 'All genres',
                            selected: _genre == null,
                            onTap: () {
                              setState(() => _genre = null);
                              _run();
                            },
                          );
                        }
                        final genre = _genres[index - 1];
                        return AuroraChip(
                          label: genre.name,
                          selected: _genre?.id == genre.id,
                          onTap: () {
                            setState(() => _genre = _genre?.id == genre.id ? null : genre);
                            _run();
                          },
                        );
                      },
                    ),
                  ),
                ],
                if (showingHistory) ...[
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                    child: Row(
                      children: [
                        Text('Recent searches', style: context.texts.labelMedium?.copyWith(color: colors.mutedDim)),
                        const Spacer(),
                        GestureDetector(
                          onTap: () => context.read<AppState>().clearSearchHistory(),
                          child: Text('Clear', style: context.texts.labelMedium?.copyWith(color: colors.accent, fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final term in app.searchHistory)
                          AuroraChip(label: term, icon: Icons.history_rounded, onTap: () => _useHistory(term)),
                      ],
                    ),
                  ),
                ],
                if (showingSuggestions && _browse.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 0),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: SectionHeader(title: _typeFilter == null ? 'Trending right now' : 'Popular right now'),
                    ),
                  ),
                ] else
                  const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(child: body),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final hasText = controller.text.isNotEmpty;
    return Reveal(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: colors.surface.withValues(alpha: 0.9),
          border: Border.all(color: colors.lineStrong),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 22, offset: const Offset(0, 10)),
          ],
        ),
        child: Row(
          children: [
            const SizedBox(width: 16),
            Icon(Icons.search_rounded, color: colors.muted, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: controller,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                textInputAction: TextInputAction.search,
                style: context.texts.bodyLarge?.copyWith(fontSize: 15),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'Search movies, series…',
                  hintStyle: context.texts.bodyLarge?.copyWith(color: colors.mutedDim, fontSize: 15),
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ),
            if (hasText)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GlassIconButton(
                  icon: Icons.close_rounded,
                  size: 34,
                  iconSize: 16,
                  onTap: onClear,
                ),
              )
            else
              const SizedBox(width: 16),
          ],
        ),
      ),
    );
  }
}
