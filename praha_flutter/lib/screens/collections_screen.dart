import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/collections_data.dart';
import '../models/media_item.dart';
import '../navigation.dart';
import '../services/app_state.dart';
import '../services/tmdb_client.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/poster_card.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';

const List<({String id, String label})> _collectionFilters = [
  (id: 'all', label: 'All'),
  (id: 'franchise', label: 'Movie franchises'),
  (id: 'universe', label: 'Shared universes'),
];

/// Collections — the curated franchises and shared universes from the React
/// app's data/collections.ts, plus TMDB's collection search for everything
/// else. A collection opens straight on its titles in release order.
class CollectionsScreen extends StatefulWidget {
  const CollectionsScreen({super.key});

  @override
  State<CollectionsScreen> createState() => _CollectionsScreenState();
}

class _CollectionsScreenState extends State<CollectionsScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  String _filter = 'all';
  String _query = '';
  List<TmdbCollectionSummary> _remote = const [];
  bool _searching = false;
  String? _error;
  int _token = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      _query = _search.text.trim();
      _runSearch();
    });
    setState(() {});
  }

  Future<void> _runSearch() async {
    final query = _query;
    final token = ++_token;
    if (query.isEmpty) {
      setState(() {
        _remote = const [];
        _searching = false;
        _error = null;
      });
      return;
    }
    final tmdb = context.read<AppState>().tmdb;
    if (tmdb == null) {
      setState(() {
        _searching = false;
        _error = 'Connect a TMDB key to search TMDB collections.';
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final results = await tmdb.searchCollections(query);
      if (!mounted || token != _token) return;
      setState(() {
        _remote = results;
        _searching = false;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _searching = false;
        _error = error is TmdbException ? error.message : 'TMDB collections could not be loaded.';
      });
    }
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    _query = '';
    _runSearch();
  }

  void _openCurated(FeaturedCollection collection) {
    Navigator.of(context).push(prahaRoute(CollectionDetailScreen(curated: collection)));
  }

  void _openRemote(TmdbCollectionSummary collection) {
    Navigator.of(context).push(prahaRoute(CollectionDetailScreen(remote: collection)));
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
                        Text('Collections', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text('Franchises & shared universes', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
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
                          hintText: 'Search TMDB collections',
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
            if (_query.isEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                  itemCount: _collectionFilters.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final filter = _collectionFilters[index];
                    return AuroraChip(
                      label: filter.label,
                      selected: _filter == filter.id,
                      onTap: () => setState(() => _filter = filter.id),
                    );
                  },
                ),
              ),
            ],
            Expanded(child: _buildBody(context, colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, PrahaColors colors) {
    if (_query.isNotEmpty) {
      if (_searching && _remote.isEmpty) {
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
          itemCount: 5,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, _) => const ShimmerBox(height: 92, radius: 20),
        );
      }
      if (_error != null && _remote.isEmpty) {
        return EmptyState(
          icon: Icons.layers_rounded,
          title: 'Search couldn’t run',
          message: _error!,
          action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _runSearch),
        );
      }
      if (_remote.isEmpty) {
        return EmptyState(
          icon: Icons.layers_rounded,
          title: 'No collections match “$_query”',
          message: 'Try the franchise name, like “Harry Potter” or “Fast”.',
        );
      }
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 34),
        itemCount: _remote.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final collection = _remote[index];
          return GlassCard(
            padding: const EdgeInsets.all(10),
            radius: 20,
            onTap: () => _openRemote(collection),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 58,
                    height: 86,
                    child: RemoteImage(url: collection.posterUrl ?? '', fallbackIcon: Icons.layers_rounded),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(collection.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5, height: 1.25)),
                      const SizedBox(height: 6),
                      const MetaTag(label: 'TMDB collection'),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
              ],
            ),
          );
        },
      );
    }

    final curated = featuredCollections.where((c) => _filter == 'all' || c.kind == _filter).toList();
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 34),
      itemCount: curated.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final collection = curated[index];
        return GlassCard(
          padding: const EdgeInsets.all(14),
          radius: 20,
          onTap: () => _openCurated(collection),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    colors: [colors.accent.withValues(alpha: 0.24), colors.accentAlt.withValues(alpha: 0.12)],
                  ),
                  border: Border.all(color: colors.accent.withValues(alpha: 0.32)),
                ),
                child: Icon(Icons.layers_rounded, color: colors.accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(collection.title, style: context.texts.titleSmall?.copyWith(fontSize: 14)),
                    const SizedBox(height: 3),
                    Text(
                      '${collection.kindLabel} · ${collection.members.length} titles${collection.aliases != null ? ' · ${collection.aliases}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.2),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
            ],
          ),
        );
      },
    );
  }
}

/// One collection: curated members (local data) or a TMDB collection's films
/// fetched by id, shown as posters in release order.
class CollectionDetailScreen extends StatefulWidget {
  const CollectionDetailScreen({super.key, this.curated, this.remote});

  final FeaturedCollection? curated;
  final TmdbCollectionSummary? remote;

  @override
  State<CollectionDetailScreen> createState() => _CollectionDetailScreenState();
}

class _CollectionDetailScreenState extends State<CollectionDetailScreen> {
  List<MediaItem> _items = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final curated = widget.curated;
    if (curated != null) {
      _items = [for (final member in curated.members) member.toMediaItem()];
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadRemote();
      });
    }
  }

  Future<void> _loadRemote() async {
    final remote = widget.remote;
    if (remote == null) return;
    final tmdb = context.read<AppState>().tmdb;
    if (tmdb == null) {
      setState(() => _error = 'Connect a TMDB key to open TMDB collections.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await tmdb.collectionMovies(remote.id);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is TmdbException ? error.message : 'This collection could not be loaded.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final title = widget.curated?.title ?? widget.remote?.title ?? 'Collection';
    final kindLabel = widget.curated?.kindLabel ?? 'TMDB collection';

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
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.headlineMedium?.copyWith(fontSize: 22)),
                        Text(
                          _loading ? '$kindLabel · loading…' : '$kindLabel · ${_items.length} titles',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: _buildBody(context, colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, PrahaColors colors) {
    if (_loading) {
      return const Padding(padding: EdgeInsets.only(top: 6), child: SkeletonGrid(count: 9));
    }
    if (_error != null) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Collection couldn’t load',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _loadRemote),
      );
    }
    if (_items.isEmpty) {
      return const EmptyState(
        icon: Icons.layers_rounded,
        title: 'No titles here',
        message: 'TMDB listed no films in this collection.',
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 34),
      gridDelegate: posterGridDelegate,
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final item = _items[index];
        return PosterCard(
          item: item,
          revealIndex: index > 12 ? 12 : index,
          onTap: () => openDetails(context, item),
        );
      },
    );
  }
}
