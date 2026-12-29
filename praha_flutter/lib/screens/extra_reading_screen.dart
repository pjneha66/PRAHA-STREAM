import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../navigation.dart';
import '../services/app_state.dart';
import '../services/reading_engines.dart';
import '../services/reading_saved.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/reading_source_directory.dart';
import '../widgets/remote_image.dart';
import 'eco_manga_screen.dart';

/// The extra comic & manga sources ported from the React app: Sanka Comic
/// (BacaKomik, Komikindo, Shinigami, Kiryuu), Comick's WEBTOON gateway,
/// MangaDex, Twokinds, Pepper&Carrot, WeebCentral, WEBTOON English and the
/// Kotatsu providers (MangaKatana, MangaTellers, Guya Cubari).
class ExtraReadingScreen extends StatefulWidget {
  const ExtraReadingScreen({super.key, this.kind = 'comic'});

  /// `comic` lists the comic sources; `manga` the extra manga sources.
  final String kind;

  @override
  State<ExtraReadingScreen> createState() => _ExtraReadingScreenState();
}

class _ExtraReadingScreenState extends State<ExtraReadingScreen> {
  final TextEditingController _search = TextEditingController();
  List<ReadingSourceInfo> _sources = const [];
  String _source = '';
  String _feed = 'latest';
  List<ReadingTitle> _items = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;
  int _page = 1;
  int _token = 0;

  bool get _isManga => widget.kind == 'manga';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final all = await ReadingEngines.comicSources();
    final list = _isManga
        ? all.where((source) => const ['weebcentral', 'webtoons', 'mangakatana', 'mangatellers', 'guyacubari'].contains(source.id)).toList()
        : all.where((source) => const ['webtoons'].contains(source.id) == false).toList();
    if (!mounted) return;
    setState(() {
      _sources = list;
      _source = list.isEmpty ? '' : list.first.id;
    });
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    if (_source.isEmpty) return;
    final token = ++_token;
    final page = reset ? 1 : _page + 1;
    setState(() {
      if (reset) {
        _loading = true;
        _error = null;
        _items = const [];
      } else {
        _loadingMore = true;
      }
    });
    try {
      final query = _search.text.trim();
      ReadingTitlesPage result;
      if (_source == 'weebcentral') {
        result = ReadingTitlesPage(items: await ReadingEngines.weebcentralCatalog(query, page), hasMore: false, page: page);
      } else if (_source == 'webtoons') {
        result = await ReadingEngines.webtoonsCatalog(query, page);
      } else if (const ['mangakatana', 'mangatellers', 'guyacubari'].contains(_source)) {
        result = await ReadingEngines.kotatsuCatalog(_source, query, page);
      } else {
        result = await ReadingEngines.titles(kind: 'comic', source: _source, query: query, feed: _feed, page: page);
      }
      if (!mounted || token != _token) return;
      setState(() {
        _items = reset ? result.items : [..._items, ...result.items];
        _hasMore = result.hasMore;
        _page = page;
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = 'This source could not be loaded right now.';
      });
    }
  }

  void _onSource(String id) {
    if (_source == id) return;
    setState(() => _source = id);
    _load(reset: true);
  }

  String get _sourceLabel => _sources.where((source) => source.id == _source).map((source) => source.label).firstOrNull ?? _source;

  Future<void> _openDirectory() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.7,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(width: 42, height: 4, decoration: BoxDecoration(color: sheetContext.praha.mutedDim.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(99))),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 4),
                child: Row(
                  children: [
                    Expanded(child: Text('Source directories', style: sheetContext.texts.titleLarge?.copyWith(fontSize: 19))),
                    GlassIconButton(icon: Icons.close_rounded, size: 34, iconSize: 16, onTap: () => Navigator.of(sheetContext).pop()),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                  children: [
                    ReadingSourceDirectory(
                      repository: 'kotatsu',
                      label: 'Kotatsu Redo',
                      collapseListings: true,
                      initiallyOpen: true,
                      readers: {
                        'MangaKatana': () {
                          Navigator.of(sheetContext).pop();
                          _onSource('mangakatana');
                        },
                        'MangaTellers': () {
                          Navigator.of(sheetContext).pop();
                          _onSource('mangatellers');
                        },
                        'Guya Cubari': () {
                          Navigator.of(sheetContext).pop();
                          _onSource('guyacubari');
                        },
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_isManga ? 'More manga sources' : 'Comic sources', style: context.texts.headlineMedium?.copyWith(fontSize: 23)),
                        Text('$_sourceLabel · ${_isManga ? 'WeebCentral, WEBTOON & Kotatsu' : 'Sanka, Comick, MangaDex & more'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                  GlassIconButton(
                    icon: Icons.explore_rounded,
                    size: 38,
                    iconSize: 18,
                    tooltip: 'Kotatsu source directory',
                    onTap: _openDirectory,
                  ),
                  if (_isManga) ...[
                    const SizedBox(width: 6),
                    GlassIconButton(
                      icon: Icons.extension_rounded,
                      size: 38,
                      iconSize: 18,
                      tooltip: 'Manga extensions',
                      onTap: () => Navigator.of(context).push(prahaRoute(const EcoMangaScreen())),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                itemCount: _sources.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) => AuroraChip(
                  label: _sources[index].label,
                  selected: _sources[index].id == _source,
                  onTap: () => _onSource(_sources[index].id),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: colors.surface.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.line),
                      ),
                      child: TextField(
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _load(reset: true),
                        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.search_rounded, size: 18, color: colors.mutedDim),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                          hintText: 'Search $_sourceLabel',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
                        ),
                      ),
                    ),
                  ),
                  if (!_isManga && !const ['mangakatana', 'mangatellers', 'guyacubari'].contains(_source)) ...[
                    const SizedBox(width: 8),
                    AuroraChip(
                      label: _feed == 'latest' ? 'Latest' : 'Popular',
                      selected: _feed == 'popular',
                      onTap: () {
                        setState(() => _feed = _feed == 'latest' ? 'popular' : 'latest');
                        _load(reset: true);
                      },
                    ),
                  ],
                ],
              ),
            ),
            Expanded(child: _buildBody(colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PrahaColors colors) {
    if (_loading) return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 26, PrahaSpace.pageH, 30),
        children: [
          EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Source unavailable',
            message: _error!,
            action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: () => _load(reset: true)),
          ),
        ],
      );
    }
    if (_items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 26, PrahaSpace.pageH, 30),
        children: [
          EmptyState(
            icon: Icons.search_off_rounded,
            title: 'Nothing found',
            message: '$_sourceLabel listed nothing for this ${_search.text.trim().isEmpty ? 'feed' : 'search'}.',
            action: GradientButton(label: 'Reload', icon: Icons.refresh_rounded, onTap: () => _load(reset: true)),
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 32),
      children: [
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.56,
          ),
          itemCount: _items.length,
          itemBuilder: (context, index) {
            final item = _items[index];
            return Pressable(
              scale: 0.96,
              onTap: () => Navigator.of(context).push(prahaRoute(ExtraReadingDetailScreen(
                source: _source,
                title: item,
              ))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: RemoteImage(
                      url: item.poster ?? '',
                      radius: BorderRadius.circular(13),
                      fallbackIcon: Icons.auto_stories_rounded,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.25)),
                ],
              ),
            );
          },
        ),
        if (_hasMore) ...[
          const SizedBox(height: 14),
          GradientButton(
            label: _loadingMore ? 'Loading…' : 'Load more',
            icon: Icons.expand_more_rounded,
            height: 42,
            busy: _loadingMore,
            onTap: _loadingMore ? null : () => _load(reset: false),
          ),
        ],
      ],
    );
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}

class ExtraReadingDetailScreen extends StatefulWidget {
  const ExtraReadingDetailScreen({super.key, required this.source, required this.title});

  final String source;
  final ReadingTitle title;

  @override
  State<ExtraReadingDetailScreen> createState() => _ExtraReadingDetailScreenState();
}

class _ExtraReadingDetailScreenState extends State<ExtraReadingDetailScreen> {
  ReadingDetail _detail = const ReadingDetail();
  bool _loading = true;
  String? _error;
  int _chapterPage = 1;
  bool _ascending = false;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _checkSaved();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _checkSaved() async {
    final saved = await ReadingSavedService.isSaved(widget.source, widget.title.id);
    if (mounted) setState(() => _saved = saved);
  }

  Future<void> _toggleSaved() async {
    final now = await ReadingSavedService.toggle(widget.source, widget.title);
    if (!mounted) return;
    setState(() => _saved = now);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(now ? 'Saved to your reading list.' : 'Removed from your reading list.')));
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final source = widget.source;
      final title = widget.title;
      ReadingDetail detail;
      if (source == 'weebcentral') {
        final info = await ReadingEngines.weebcentralDetail(title.slug);
        final chapters = await ReadingEngines.weebcentralChapters(title.slug);
        detail = ReadingDetail(
          title: '${info['title'] ?? title.title}',
          poster: '${info['coverNormal'] ?? info['coverSmall'] ?? title.poster ?? ''}',
          summary: info['synopsis'] as String?,
          author: info['author'] as String?,
          status: info['status'] as String?,
          genres: (info['tags'] as List?)?.whereType<String>().toList() ?? title.genres,
          chapters: chapters,
        );
      } else if (source == 'webtoons') {
        final item = {
          'id': title.id,
          'url': title.sourceUrl ?? '',
          'title': title.title,
          'type': title.comicType ?? 'WEBTOON',
          'coverSmall': title.poster ?? '',
          'coverNormal': title.poster ?? '',
        };
        final chapters = await ReadingEngines.webtoonsChapters(item, 1);
        detail = ReadingDetail(
          title: title.title,
          poster: title.poster,
          summary: title.summary,
          chapters: chapters,
        );
      } else if (const ['mangakatana', 'mangatellers', 'guyacubari'].contains(source)) {
        final item = {
          'id': title.id,
          'url': title.sourceUrl ?? title.slug,
          'title': title.title,
          'type': title.comicType ?? 'Manga',
          'coverSmall': title.poster ?? '',
          'coverNormal': title.poster ?? '',
          'kotatsuProvider': source,
        };
        final chapters = await ReadingEngines.kotatsuChapters(source, item);
        detail = ReadingDetail(
          title: title.title,
          poster: title.poster,
          summary: title.summary,
          chapters: chapters,
        );
      } else {
        detail = await ReadingEngines.detail(
          source: source,
          slug: title.slug,
          detailPath: title.detailPath ?? title.sourceUrl,
          page: _chapterPage,
        );
      }
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'This title could not be opened.';
      });
    }
  }

  Future<void> _loadMoreChapters() async {
    final next = _chapterPage + 1;
    setState(() => _chapterPage = next);
    try {
      final detail = await ReadingEngines.detail(
        source: widget.source,
        slug: widget.title.slug,
        detailPath: widget.title.detailPath ?? widget.title.sourceUrl,
        page: next,
      );
      if (!mounted) return;
      setState(() {
        _detail = ReadingDetail(
          title: _detail.title,
          poster: _detail.poster,
          summary: _detail.summary,
          status: _detail.status,
          author: _detail.author,
          rating: _detail.rating,
          comicType: _detail.comicType,
          genres: _detail.genres,
          chapters: [..._detail.chapters, ...detail.chapters],
          nextChapterPage: detail.nextChapterPage,
        );
      });
    } catch (_) {
      if (mounted) setState(() => _chapterPage = _chapterPage - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final title = widget.title;
    final poster = (_detail.poster ?? '').isNotEmpty ? _detail.poster! : (title.poster ?? '');
    final name = _detail.title.isNotEmpty ? _detail.title : title.title;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 18))),
                  GlassIconButton(icon: _saved ? Icons.bookmark_rounded : Icons.bookmark_add_outlined, size: 36, iconSize: 17, tooltip: 'Save', onTap: _toggleSaved),
                  const SizedBox(width: 6),
                  GlassIconButton(icon: _ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 36, iconSize: 17, tooltip: 'Chapter order', onTap: () => setState(() => _ascending = !_ascending)),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: EmptyState(
                              icon: Icons.cloud_off_rounded,
                              title: 'Could not open',
                              message: _error!,
                              action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _load),
                            ),
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 32),
                          children: [
                            GlassCard(
                              padding: const EdgeInsets.all(14),
                              radius: 22,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  RemoteImage(url: poster, width: 96, height: 142, radius: BorderRadius.circular(12), fallbackIcon: Icons.auto_stories_rounded),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(name, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.titleMedium),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            MetaTag(label: widget.source),
                                            if (_detail.comicType != null && _detail.comicType!.isNotEmpty) MetaTag(label: _detail.comicType!),
                                            if (_detail.status != null && _detail.status!.isNotEmpty) MetaTag(label: _detail.status!),
                                            if (_detail.author != null && _detail.author!.isNotEmpty) MetaTag(label: _detail.author!),
                                          ],
                                        ),
                                        if ((_detail.summary ?? '').isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          Text(
                                            _detail.summary!,
                                            maxLines: 5,
                                            overflow: TextOverflow.ellipsis,
                                            style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5, height: 1.45),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text('Chapters · ${_detail.chapters.length} · ${_ascending ? 'oldest first' : 'newest first'}', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                            const SizedBox(height: 6),
                            if (_detail.chapters.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 18),
                                child: EmptyState(icon: Icons.menu_book_rounded, title: 'No chapters', message: 'This source listed no readable chapters for the title.'),
                              )
                            else
                              Builder(builder: (context) {
                                final order = List<int>.generate(_detail.chapters.length, (i) => i);
                                if (_ascending) order.setAll(0, order.reversed.toList());
                                return GlassCard(
                                  padding: EdgeInsets.zero,
                                  radius: 20,
                                  child: Column(
                                    children: [
                                      for (var pos = 0; pos < order.length; pos++) ...[
                                        if (pos > 0) Divider(color: colors.line, height: 1, indent: 16),
                                        Builder(builder: (context) {
                                          final i = order[pos];
                                          return ListTile(
                                            dense: true,
                                            title: Text(_detail.chapters[i].title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.8)),
                                            subtitle: _detail.chapters[i].date != null && _detail.chapters[i].date!.isNotEmpty
                                                ? Text(_detail.chapters[i].date!, style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 10.5))
                                                : null,
                                            trailing: Icon(Icons.chevron_right_rounded, color: colors.muted),
                                            onTap: () => Navigator.of(context).push(prahaRoute(ExtraReadingReaderScreen(
                                              source: widget.source,
                                              seriesTitle: name,
                                              title: title,
                                              detail: _detail,
                                              startIndex: i,
                                            ))),
                                          );
                                        }),
                                      ],
                                    ],
                                  ),
                                );
                              }),
                            if ((_detail.nextChapterPage ?? 0) > 0) ...[
                              const SizedBox(height: 12),
                              GradientButton(
                                label: 'Load more chapters',
                                icon: Icons.expand_more_rounded,
                                height: 42,
                                muted: true,
                                onTap: _loadMoreChapters,
                              ),
                            ],
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class ExtraReadingReaderScreen extends StatefulWidget {
  const ExtraReadingReaderScreen({
    super.key,
    required this.source,
    required this.seriesTitle,
    required this.title,
    required this.detail,
    required this.startIndex,
  });

  final String source;
  final String seriesTitle;
  final ReadingTitle title;
  final ReadingDetail detail;
  final int startIndex;

  @override
  State<ExtraReadingReaderScreen> createState() => _ExtraReadingReaderScreenState();
}

class _ExtraReadingReaderScreenState extends State<ExtraReadingReaderScreen> {
  late int _index = widget.startIndex;
  List<String> _pages = const [];
  bool _loading = true;
  String? _error;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final token = ++_token;
    setState(() {
      _loading = true;
      _error = null;
      _pages = const [];
    });
    try {
      final chapter = widget.detail.chapters[_index];
      final source = widget.source;
      List<String> pages;
      if (source == 'weebcentral') {
        pages = await ReadingEngines.weebcentralPages(chapter.id);
      } else if (source == 'webtoons') {
        pages = await ReadingEngines.webtoonsPages({
          'id': chapter.id,
          'url': chapter.chapterPath ?? chapter.slug,
          'name': chapter.title,
        });
      } else if (const ['mangakatana', 'mangatellers', 'guyacubari'].contains(source)) {
        pages = await ReadingEngines.kotatsuPages(source, chapter.toEngineJson());
      } else {
        pages = await ReadingEngines.pages(
          source: source,
          slug: chapter.slug,
          chapterPath: chapter.chapterPath,
        );
      }
      if (!mounted || token != _token) return;
      setState(() {
        _pages = pages;
        _loading = false;
        if (pages.isEmpty) _error = 'This chapter listed no page images.';
      });
      _remember(chapter);
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = 'This chapter could not be loaded.';
      });
    }
  }

  void _remember(ReadingChapter chapter) {
    try {
      context.read<AppState>().recordMangaRead(RecentManga(
            mangaId: '${widget.source}:${widget.title.id}',
            title: widget.seriesTitle,
            chapterId: chapter.id,
            chapterTitle: chapter.title,
            coverUrl: widget.title.poster,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ));
    } catch (_) {
      // Reading history is optional outside a provider tree.
    }
  }

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.detail.chapters.length) return;
    setState(() => _index = next);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final chapter = widget.detail.chapters.isEmpty ? null : widget.detail.chapters[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              color: colors.bg,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, size: 36, iconSize: 17, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.seriesTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.5)),
                        Text(chapter?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11)),
                      ],
                    ),
                  ),
                  Text('${_index + 1}/${widget.detail.chapters.length}', style: context.texts.labelSmall?.copyWith(color: colors.muted, fontSize: 10.5)),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: EmptyState(
                              icon: Icons.broken_image_rounded,
                              title: 'No pages',
                              message: _error!,
                              action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _load),
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.zero,
                          itemCount: _pages.length,
                          itemBuilder: (context, index) => InteractiveViewer(
                            minScale: 1,
                            maxScale: 3,
                            child: RemoteImage(
                              url: _pages[index],
                              fit: BoxFit.fitWidth,
                              fallbackIcon: Icons.image_rounded,
                            ),
                          ),
                        ),
            ),
            Container(
              color: colors.bg,
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: GradientButton(
                      label: 'Prev',
                      icon: Icons.chevron_left_rounded,
                      height: 36,
                      muted: true,
                      onTap: _index > 0 ? () => _go(-1) : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GradientButton(
                      label: 'Next',
                      icon: Icons.chevron_right_rounded,
                      height: 36,
                      onTap: _index + 1 < widget.detail.chapters.length ? () => _go(1) : null,
                    ),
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
