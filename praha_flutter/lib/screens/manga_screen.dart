import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/manga_sites.dart';
import '../navigation.dart';
import '../services/app_state.dart';
import '../services/manga_engines.dart';
import '../services/manga_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'manga_detail_screen.dart';
import 'site_manga_detail_screen.dart';
import 'extra_reading_screen.dart';

/// Manga — MangaDex's public catalog by default, plus the whole VyseTV roster
/// of 308 sites through the ported parser engines (Madara, MangaThemesia,
/// GigaViewer, MANGA Plus and the rest).
class MangaScreen extends StatefulWidget {
  const MangaScreen({super.key});

  @override
  State<MangaScreen> createState() => _MangaScreenState();
}

class _MangaScreenState extends State<MangaScreen> {
  final MangaService _service = MangaService();
  final MangaEngines _engines = MangaEngines();
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  static const int _sitePageSize = 20;

  List<MangaTitle> _items = const [];
  List<SiteMangaCard> _siteItems = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _latest = false;
  String? _error;
  String _query = '';
  int _token = 0;
  int _offset = 0;
  int _sitePage = 1;
  bool _siteMore = false;
  MangaSite? _site;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(reset: true);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _service.dispose();
    _engines.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    final token = ++_token;
    final site = _site;
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _offset = 0;
        _sitePage = 1;
        _siteMore = false;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      if (site == null) {
        final items = await _service.catalog(
          query: _query,
          latest: _latest,
          offset: reset ? 0 : _offset,
        );
        if (!mounted || token != _token) return;
        setState(() {
          if (reset) {
            _items = items;
            _offset = items.length;
          } else {
            _items = [..._items, ...items];
            _offset += items.length;
          }
          _loading = false;
          _loadingMore = false;
        });
      } else {
        final page = reset ? 1 : _sitePage + 1;
        final items = _query.isEmpty
            ? await _engines.listSite(site, _latest ? 'Latest' : 'Popular', page: page)
            : await _engines.searchSite(site, _query, page: page);
        if (!mounted || token != _token) return;
        setState(() {
          if (reset) {
            _siteItems = items;
          } else {
            _siteItems = [..._siteItems, ...items];
          }
          _sitePage = page;
          _siteMore = items.length >= _sitePageSize;
          _loading = false;
          _loadingMore = false;
        });
      }
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (reset) {
          _error = error is MangaException
              ? error.message
              : error is MangaSiteException
                  ? error.message
                  : '${site?.name ?? 'MangaDex'} could not be reached.';
        }
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 420), () {
      _query = _search.text.trim();
      _load(reset: true);
    });
    setState(() {});
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    _query = '';
    _load(reset: true);
  }

  void _setMode({required bool latest}) {
    if (_latest == latest) return;
    setState(() => _latest = latest);
    _load(reset: true);
  }

  void _openTitle(MangaTitle title) {
    Navigator.of(context).push(prahaRoute(MangaDetailScreen(title: title)));
  }

  void _openSiteCard(MangaSite site, SiteMangaCard card) {
    Navigator.of(context).push(prahaRoute(SiteMangaDetailScreen(site: site, card: card)));
  }

  void _openRecent(RecentManga recent) {
    final raw = recent.mangaId;
    final divider = raw.indexOf('|');
    if (divider > 0) {
      final siteId = raw.substring(0, divider);
      final url = raw.substring(divider + 1);
      final site = kMangaSites.where((entry) => entry.id == siteId).firstOrNull;
      if (site != null && url.isNotEmpty) {
        _openSiteCard(
          site,
          SiteMangaCard(id: url, url: url, title: recent.title, cover: recent.coverUrl),
        );
        return;
      }
    }
    _openTitle(MangaTitle(id: raw, title: recent.title, coverUrl: recent.coverUrl));
  }

  Future<void> _pickSource() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => MangaSitePickerSheet(selectedSiteId: _site?.id),
    );
    if (picked == null || !mounted) return;
    final next = picked == 'mangadex' ? null : kMangaSites.where((entry) => entry.id == picked).firstOrNull;
    if (picked != 'mangadex' && next == null) return;
    setState(() {
      _site = next;
      _items = const [];
      _siteItems = const [];
    });
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final showRecent = _query.isEmpty && app.recentManga.isNotEmpty && _site == null;
    final hasMore = _site == null ? _items.length >= MangaService.pageSize : _siteMore;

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
                        Text('Manga', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          _site == null
                              ? 'MangaDex · posters, chapters and a full-page reader'
                              : '${_site!.name} · ${_site!.engine} engine · ${_site!.lang}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  GlassIconButton(
                    icon: Icons.auto_stories_rounded,
                    tooltip: 'More manga sources',
                    onTap: () => Navigator.of(context).push(prahaRoute(const ExtraReadingScreen(kind: 'manga'))),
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
                          hintText: _site == null ? 'Search manga by title' : 'Search ${_site!.name}',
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
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                children: [
                  AuroraChip(
                    label: _site?.name ?? 'MangaDex',
                    icon: Icons.tune_rounded,
                    selected: _site != null,
                    onTap: _pickSource,
                  ),
                  const SizedBox(width: 8),
                  AuroraChip(label: 'Popular', icon: Icons.local_fire_department_rounded, selected: !_latest, onTap: () => _setMode(latest: false)),
                  const SizedBox(width: 8),
                  AuroraChip(label: 'Latest', icon: Icons.bolt_rounded, selected: _latest, onTap: () => _setMode(latest: true)),
                ],
              ),
            ),
            Expanded(child: _buildBody(context, app, colors, showRecent, hasMore)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, AppState app, PrahaColors colors, bool showRecent, bool hasMore) {
    final site = _site;
    if (_loading && _items.isEmpty && _siteItems.isEmpty) {
      return const Padding(padding: EdgeInsets.only(top: 10), child: SkeletonGrid(count: 9));
    }
    if (_error != null && _items.isEmpty && _siteItems.isEmpty) {
      return EmptyState(
        icon: Icons.menu_book_rounded,
        title: '${site?.name ?? 'MangaDex'} couldn’t load',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: () => _load(reset: true)),
      );
    }
    final empty = site == null ? _items.isEmpty : _siteItems.isEmpty;
    if (empty) {
      return EmptyState(
        icon: Icons.menu_book_rounded,
        title: _query.isEmpty ? 'No manga here' : 'No matches for “$_query”',
        message: _query.isEmpty
            ? 'Try another tab or another source.'
            : site == null
                ? 'Try a shorter title, or switch Popular / Latest.'
                : 'Try a shorter title, or pick another source.',
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 30),
      children: [
        if (showRecent)
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                  child: Text('Continue reading', style: context.texts.titleMedium),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 168,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                    itemCount: app.recentManga.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final recent = app.recentManga[index];
                      return SizedBox(
                        width: 96,
                        child: Pressable(
                          onTap: () => _openRecent(recent),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AspectRatio(
                                aspectRatio: 2 / 3,
                                child: RemoteImage(url: recent.coverUrl ?? '', radius: BorderRadius.circular(14), fallbackIcon: Icons.menu_book_rounded),
                              ),
                              const SizedBox(height: 6),
                              Text(recent.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.text, fontSize: 10.5)),
                              Text(recent.chapterTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 9.5)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 10),
          child: Text(
            _query.isEmpty ? (_latest ? 'Latest updates' : 'Popular now') : 'Search results',
            style: context.texts.titleLarge?.copyWith(fontSize: 18),
          ),
        ),
        if (site == null)
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
            gridDelegate: posterGridDelegate,
            itemCount: _items.length,
            itemBuilder: (context, index) {
              final manga = _items[index];
              return Reveal(
                index: index > 10 ? 10 : index,
                offsetY: 12,
                child: _MangaCard(
                  title: manga.title,
                  coverUrl: manga.coverUrl,
                  subtitle: [
                    if ((manga.year ?? '').isNotEmpty) manga.year!,
                    if ((manga.status ?? '').isNotEmpty) _capitalize(manga.status!),
                  ].join(' · '),
                  accentSubtitle: null,
                  onTap: () => _openTitle(manga),
                ),
              );
            },
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
            gridDelegate: posterGridDelegate,
            itemCount: _siteItems.length,
            itemBuilder: (context, index) {
              final card = _siteItems[index];
              return Reveal(
                index: index > 10 ? 10 : index,
                offsetY: 12,
                child: _MangaCard(
                  title: card.title,
                  coverUrl: card.cover,
                  subtitle: card.author ?? '',
                  accentSubtitle: site.name,
                  onTap: () => _openSiteCard(site, card),
                ),
              );
            },
          ),
        const SizedBox(height: 14),
        if (hasMore)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
            child: GradientButton(
              label: _loadingMore ? 'Loading…' : 'Load more',
              icon: Icons.expand_more_rounded,
              muted: true,
              expand: true,
              height: 46,
              busy: _loadingMore,
              onTap: _loadingMore ? null : () => _load(reset: false),
            ),
          ),
      ],
    );
  }

  static String _capitalize(String value) => value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';
}

class _MangaCard extends StatelessWidget {
  const _MangaCard({
    required this.title,
    required this.coverUrl,
    required this.subtitle,
    required this.accentSubtitle,
    required this.onTap,
  });

  final String title;
  final String? coverUrl;
  final String subtitle;
  final String? accentSubtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Pressable(
      onTap: onTap,
      scale: 0.95,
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
              child: RemoteImage(
                url: coverUrl ?? '',
                radius: BorderRadius.circular(17),
                fallbackIcon: Icons.menu_book_rounded,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.4, height: 1.25)),
          if (subtitle.isNotEmpty || (accentSubtitle ?? '').isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              accentSubtitle ?? subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.texts.labelSmall?.copyWith(
                color: accentSubtitle != null ? colors.accent : colors.mutedDim,
                fontSize: 10.3,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
