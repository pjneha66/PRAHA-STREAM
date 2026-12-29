import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/manga_sites.dart';
import '../services/app_state.dart';
import '../services/manga_engines.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';

/// One series on a roster manga site: its cover and the chapter list the
/// engine parses from that site.
class SiteMangaDetailScreen extends StatefulWidget {
  const SiteMangaDetailScreen({super.key, required this.site, required this.card});

  final MangaSite site;
  final SiteMangaCard card;

  @override
  State<SiteMangaDetailScreen> createState() => _SiteMangaDetailScreenState();
}

class _SiteMangaDetailScreenState extends State<SiteMangaDetailScreen> {
  final MangaEngines _engines = MangaEngines();
  List<SiteChapterLink> _chapters = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _engines.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final chapters = await _engines.chaptersOf(widget.site, widget.card.url);
      if (!mounted) return;
      setState(() {
        _chapters = chapters;
        _loading = false;
        if (chapters.isEmpty) _error = '${widget.site.name} listed no readable chapters for that series.';
      });
    } on MangaSiteException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '${widget.site.name} could not be read. The site may have changed its pages.';
      });
    }
  }

  void _openChapter(int index) {
    final card = widget.card;
    final site = widget.site;
    final chapters = _chapters;
    final app = context.read<AppState>();
    final chapter = chapters[index];
    app.recordMangaRead(RecentManga(
      mangaId: '${site.id}|${card.url}',
      title: card.title,
      chapterId: chapter.url,
      chapterTitle: chapter.title,
      coverUrl: card.cover,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ));
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SiteMangaReaderScreen(
        site: site,
        seriesTitle: card.title,
        coverUrl: card.cover,
        chapters: chapters,
        startIndex: index,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final card = widget.card;
    return Scaffold(
      backgroundColor: colors.bg,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset > 0 ? 8 : 14, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(child: Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge)),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 0),
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                radius: 22,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: 104,
                        height: 156,
                        child: RemoteImage(url: card.cover ?? '', fallbackIcon: Icons.menu_book_rounded),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(card.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 17.5)),
                          if ((card.author ?? '').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(card.author!, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              MetaTag(label: widget.site.name),
                              MetaTag(label: widget.site.engine),
                              if (_chapters.isNotEmpty) MetaTag(label: '${_chapters.length} chapters'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, 22, PrahaSpace.pageH, 0),
                child: Column(children: [
                  ShimmerBox(height: 52, radius: 16),
                  SizedBox(height: 10),
                  ShimmerBox(height: 52, radius: 16),
                  SizedBox(height: 10),
                  ShimmerBox(height: 52, radius: 16),
                ]),
              ),
            )
          else if (_error != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 20, PrahaSpace.pageH, 0),
                child: EmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: 'Chapters couldn’t load',
                  message: _error!,
                  action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
                ),
              ),
            )
          else ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 22, PrahaSpace.pageH, 10),
                child: Text('Chapters', style: context.texts.titleLarge?.copyWith(fontSize: 18)),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 40),
              sliver: SliverList.builder(
                itemCount: _chapters.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    radius: 16,
                    onTap: () => _openChapter(index),
                    child: Row(
                      children: [
                        Icon(Icons.auto_stories_rounded, size: 18, color: colors.accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(_chapters[index].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                        ),
                        Icon(Icons.chevron_right_rounded, color: colors.mutedDim, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The roster reader: vertical page stack for any ported engine, with the
/// per-host headers MANGA Plus needs for its signed picture URLs.
class SiteMangaReaderScreen extends StatefulWidget {
  const SiteMangaReaderScreen({
    super.key,
    required this.site,
    required this.seriesTitle,
    required this.chapters,
    required this.startIndex,
    this.coverUrl,
  });

  final MangaSite site;
  final String seriesTitle;
  final String? coverUrl;
  final List<SiteChapterLink> chapters;
  final int startIndex;

  @override
  State<SiteMangaReaderScreen> createState() => _SiteMangaReaderScreenState();
}

class _SiteMangaReaderScreenState extends State<SiteMangaReaderScreen> {
  final MangaEngines _engines = MangaEngines();
  final ScrollController _scroll = ScrollController();

  late int _index = 0;
  SitePagesResult _pages = const SitePagesResult([]);
  bool _loading = true;
  String? _error;
  bool _showOverlay = true;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _index = widget.chapters.isEmpty ? 0 : widget.startIndex.clamp(0, widget.chapters.length - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadChapter(_index);
    });
  }

  @override
  void dispose() {
    _engines.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadChapter(int index) async {
    if (widget.chapters.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'This series has no chapters.';
      });
      return;
    }
    final clamped = index.clamp(0, widget.chapters.length - 1);
    final token = ++_token;
    setState(() {
      _index = clamped;
      _loading = true;
      _error = null;
      _pages = const SitePagesResult([]);
    });
    try {
      final pages = await _engines.pagesOf(widget.site, widget.chapters[clamped].url);
      if (!mounted || token != _token) return;
      setState(() {
        _pages = pages;
        _loading = false;
        if (pages.urls.isEmpty) _error = 'This chapter listed no page images.';
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
      if (mounted) {
        context.read<AppState>().recordMangaRead(RecentManga(
              mangaId: '${widget.site.id}|${widget.site.base}',
              title: widget.seriesTitle,
              chapterId: widget.chapters[clamped].url,
              chapterTitle: widget.chapters[clamped].title,
              coverUrl: widget.coverUrl,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ));
      }
    } on MangaSiteException catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = 'These pages could not be loaded.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final chapter = widget.chapters.isEmpty ? null : widget.chapters[_index];
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _showOverlay = !_showOverlay),
            child: _pages.urls.isEmpty
                ? const SizedBox.expand()
                : ListView.builder(
                    controller: _scroll,
                    padding: EdgeInsets.only(top: topInset + 2, bottom: 90),
                    itemCount: _pages.urls.length,
                    itemBuilder: (context, index) => Image.network(
                      _pages.urls[index],
                      headers: _pages.headers.isEmpty ? null : _pages.headers,
                      fit: BoxFit.fitWidth,
                      width: double.infinity,
                      gaplessPlayback: true,
                      loadingBuilder: (context, child, progress) =>
                          progress == null ? child : const AspectRatio(aspectRatio: 0.68, child: ShimmerBox(radius: 0)),
                      errorBuilder: (context, error, stack) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                        child: Column(children: [
                          Icon(Icons.broken_image_outlined, color: colors.muted, size: 28),
                          const SizedBox(height: 8),
                          Text('Page ${index + 1} couldn’t load.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                        ]),
                      ),
                    ),
                  ),
          ),
          if (_loading) const Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
          if (_error != null && !_loading)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: GlassCard(
                  padding: const EdgeInsets.all(20),
                  radius: 24,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_off_rounded, color: colors.danger, size: 32),
                      const SizedBox(height: 10),
                      Text('Chapter couldn’t load', style: context.texts.titleLarge),
                      const SizedBox(height: 6),
                      Text(_error!, textAlign: TextAlign.center, style: context.texts.bodyMedium),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          GradientButton(label: 'Retry', icon: Icons.refresh_rounded, height: 44, onTap: () => _loadChapter(_index)),
                          const SizedBox(width: 10),
                          GradientButton(label: 'Back', muted: true, height: 44, onTap: () => Navigator.of(context).maybePop()),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          IgnorePointer(
            ignoring: !_showOverlay,
            child: AnimatedOpacity(
              opacity: _showOverlay ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: Column(
                children: [
                  Container(
                    padding: EdgeInsets.fromLTRB(12, topInset + 6, 12, 26),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black.withValues(alpha: 0.78), Colors.transparent],
                      ),
                    ),
                    child: Row(
                      children: [
                        GlassIconButton(icon: Icons.arrow_back_rounded, size: 40, iconSize: 19, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(chapter?.title ?? widget.seriesTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(color: Colors.white, fontSize: 13)),
                              Text('${widget.seriesTitle} · ${_index + 1}/${widget.chapters.length}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: Colors.white60, fontSize: 10.5)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (!_loading && _error == null)
                    Container(
                      padding: EdgeInsets.fromLTRB(14, 26, 14, bottomInset + 12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black.withValues(alpha: 0.85), Colors.transparent],
                        ),
                      ),
                      child: Row(
                        children: [
                          _SiteNavButton(label: 'Previous', icon: Icons.chevron_left_rounded, onTap: _index > 0 ? () => _loadChapter(_index - 1) : null),
                          const Spacer(),
                          Text('${_index + 1} / ${widget.chapters.length}', style: context.texts.labelMedium?.copyWith(color: Colors.white)),
                          const Spacer(),
                          _SiteNavButton(
                            label: 'Next',
                            icon: Icons.chevron_right_rounded,
                            trailingIcon: true,
                            onTap: _index < widget.chapters.length - 1 ? () => _loadChapter(_index + 1) : null,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SiteNavButton extends StatelessWidget {
  const _SiteNavButton({required this.label, required this.icon, this.onTap, this.trailingIcon = false});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool trailingIcon;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: colors.surfaceHigh.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: colors.lineStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!trailingIcon) Icon(icon, size: 18, color: onTap == null ? colors.mutedDim : colors.text),
            Text(label, style: context.texts.labelMedium?.copyWith(color: onTap == null ? colors.mutedDim : colors.text, fontSize: 12)),
            if (trailingIcon) Icon(icon, size: 18, color: onTap == null ? colors.mutedDim : colors.text),
          ],
        ),
      ),
    );
  }
}

/// A source picker for the Manga screen: MangaDex first, then the roster
/// grouped by language, with a filter box.
class MangaSitePickerSheet extends StatefulWidget {
  const MangaSitePickerSheet({super.key, this.selectedSiteId});

  final String? selectedSiteId;

  @override
  State<MangaSitePickerSheet> createState() => _MangaSitePickerSheetState();
}

class _MangaSitePickerSheetState extends State<MangaSitePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final needle = _query.toLowerCase();
    final sites = kMangaSites
        .where((site) =>
            needle.isEmpty ||
            site.name.toLowerCase().contains(needle) ||
            site.lang.toLowerCase().contains(needle) ||
            site.engine.toLowerCase().contains(needle))
        .toList();
    final languages = <String, List<MangaSite>>{};
    for (final site in sites) {
      languages.putIfAbsent(site.lang, () => []).add(site);
    }
    final ordered = languages.keys.toList()
      ..sort((a, b) => a == 'en' ? -1 : b == 'en' ? 1 : a.compareTo(b));

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 42, height: 4, decoration: BoxDecoration(color: colors.mutedDim.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(99))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Manga sources', style: context.texts.titleLarge),
                        Text('${kMangaSites.length} sites from the VyseTV roster', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.close_rounded, size: 34, iconSize: 16, onTap: () => Navigator.of(context).pop()),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                onChanged: (value) => setState(() => _query = value.trim()),
                style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: colors.surface.withValues(alpha: 0.9),
                  hintText: 'Filter by name, language or engine',
                  hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.line)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.line)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                children: [
                  _row(context, 'MangaDex', 'The public JSON API · chapters and reader', null, 'mangadex', widget.selectedSiteId == null),
                  for (final lang in ordered) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                      child: Text(
                        lang.toUpperCase(),
                        style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 10, letterSpacing: 0.8, fontWeight: FontWeight.w800),
                      ),
                    ),
                    for (final site in languages[lang]!)
                      _row(context, site.name, '${site.engine} · ${Uri.tryParse(site.base)?.host ?? site.base}', site, site.id, widget.selectedSiteId == site.id),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, String label, String subtitle, MangaSite? site, String id, bool selected) {
    final colors = context.praha;
    return Pressable(
      onTap: () => Navigator.of(context).pop(id),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? colors.accent.withValues(alpha: 0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.texts.titleSmall?.copyWith(fontSize: 13, color: selected ? colors.accent : colors.text)),
                  Text(subtitle, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.2)),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle_rounded, color: colors.accent, size: 18),
          ],
        ),
      ),
    );
  }
}
