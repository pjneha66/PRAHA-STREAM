import 'package:material_ui/material_ui.dart';

import '../services/novel_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';

/// One novel: its cover and metadata from the plugin, the chapter list (with
/// further pages when the plugin pages it) and a way into the reader.
class NovelDetailScreen extends StatefulWidget {
  const NovelDetailScreen({super.key, required this.plugin, required this.book, this.initialChapterPath});

  final NovelPluginEntry plugin;
  final NovelBook book;
  final String? initialChapterPath;

  @override
  State<NovelDetailScreen> createState() => _NovelDetailScreenState();
}

class _NovelDetailScreenState extends State<NovelDetailScreen> {
  final NovelService _service = NovelService();
  NovelDetails? _details;
  final List<NovelChapterLink> _chapters = [];
  int _loadedPages = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  bool _autoOpened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final details = await _service.novelDetails(widget.plugin, widget.book.path);
      if (!mounted) return;
      setState(() {
        _details = details;
        _chapters
          ..clear()
          ..addAll(details.chapters);
        _loadedPages = 1;
        _loading = false;
      });
      final wanted = widget.initialChapterPath;
      if (!_autoOpened && wanted != null && wanted.isNotEmpty) {
        final index = _chapters.indexWhere((chapter) => chapter.path == wanted);
        if (index >= 0) {
          _autoOpened = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openReader(index);
          });
        }
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is NovelException ? error.message : 'This plugin could not load that book.';
      });
    }
  }

  Future<void> _loadMoreChapters() async {
    final details = _details;
    final total = details?.totalPages;
    if (details == null || total == null || _loadedPages >= total || _loadingMore) return;
    setState(() => _loadingMore = true);
    final nextPage = _loadedPages + 1;
    final more = await _service.chapterPage(widget.plugin, widget.book.path, nextPage);
    if (!mounted) return;
    setState(() {
      final known = _chapters.map((chapter) => chapter.path).toSet();
      for (final chapter in more) {
        if (known.add(chapter.path)) _chapters.add(chapter);
      }
      _loadedPages = nextPage;
      _loadingMore = false;
    });
  }

  void _openReader(int index) {
    final details = _details;
    if (details == null) return;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          builder: (_) => NovelReaderScreen(
            plugin: widget.plugin,
            book: details.book,
            chapters: List<NovelChapterLink>.from(_chapters),
            startIndex: index,
          ),
        ))
        .then((_) {
      // The shelf may have a new chapter for this book.
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final details = _details;
    final book = details?.book ?? widget.book;
    final hasMore = details?.totalPages != null && _loadedPages < details!.totalPages!;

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
                  Expanded(child: Text(book.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge)),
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
                        child: RemoteImage(url: book.cover ?? '', fallbackIcon: Icons.menu_book_rounded),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(book.name, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 17.5)),
                          if ((details?.author ?? '').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(details!.author!, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              MetaTag(label: widget.plugin.name),
                              if ((details?.status ?? '').isNotEmpty) MetaTag(label: details!.status!),
                              if (_chapters.isNotEmpty) MetaTag(label: '${_chapters.length} chapters'),
                            ],
                          ),
                          if (details != null && details.genres.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [for (final genre in details.genres.take(6)) MetaTag(label: genre)],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if ((details?.summary ?? '').isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 0),
                child: Text(details!.summary!, style: context.texts.bodyMedium?.copyWith(height: 1.5)),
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
            if (_chapters.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                  child: Text('This plugin listed no chapters for the book.', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim)),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 20),
                sliver: SliverList.builder(
                  itemCount: _chapters.length,
                  itemBuilder: (context, index) {
                    final chapter = _chapters[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GlassCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        radius: 16,
                        onTap: () => _openReader(index),
                        child: Row(
                          children: [
                            Icon(Icons.auto_stories_rounded, size: 18, color: colors.accent),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(chapter.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                            ),
                            Icon(Icons.chevron_right_rounded, color: colors.mutedDim, size: 20),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (hasMore)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 30),
                  child: GradientButton(
                    label: _loadingMore ? 'Loading…' : 'Load more chapters',
                    icon: Icons.expand_more_rounded,
                    muted: true,
                    expand: true,
                    height: 46,
                    busy: _loadingMore,
                    onTap: _loadingMore ? null : _loadMoreChapters,
                  ),
                ),
              ),
            const SizedBox(height: 30),
          ],
        ],
      ),
    );
  }
}

/// The reader: the chapter's HTML split into headings and paragraphs on a calm
/// dark page, with prev/next chapter and a text-size control.
class NovelReaderScreen extends StatefulWidget {
  const NovelReaderScreen({
    super.key,
    required this.plugin,
    required this.book,
    required this.chapters,
    required this.startIndex,
  });

  final NovelPluginEntry plugin;
  final NovelBook book;
  final List<NovelChapterLink> chapters;
  final int startIndex;

  @override
  State<NovelReaderScreen> createState() => _NovelReaderScreenState();
}

class _NovelReaderScreenState extends State<NovelReaderScreen> {
  final NovelService _service = NovelService();
  final ScrollController _scroll = ScrollController();

  late int _index;
  List<NovelBlock> _blocks = const [];
  bool _loading = true;
  String? _error;
  double _fontSize = 17;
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
    _service.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadChapter(int index) async {
    if (widget.chapters.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'This book has no chapters.';
      });
      return;
    }
    final clamped = index.clamp(0, widget.chapters.length - 1);
    final token = ++_token;
    setState(() {
      _index = clamped;
      _loading = true;
      _error = null;
      _blocks = const [];
    });
    try {
      final html = await _service.chapterText(widget.plugin, widget.chapters[clamped].path);
      final blocks = novelHtmlToBlocks(html);
      if (!mounted || token != _token) return;
      setState(() {
        _blocks = blocks;
        _loading = false;
        if (blocks.isEmpty) _error = 'This chapter came back empty.';
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
      final chapter = widget.chapters[clamped];
      await _service.recordRecent(NovelRecent(
        pluginUrl: widget.plugin.url,
        pluginName: widget.plugin.name,
        book: widget.book,
        chapterPath: chapter.path,
        chapterName: chapter.name,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ));
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = error is NovelException ? error.message : 'This chapter could not be loaded.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final chapter = widget.chapters.isEmpty ? null : widget.chapters[_index];

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(12, topInset > 0 ? 6 : 12, 12, 8),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, size: 40, iconSize: 19, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(chapter?.name ?? widget.book.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                        Text('${widget.book.name} · ${_index + 1}/${widget.chapters.length}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.muted, fontSize: 10.5)),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.text_decrease_rounded, size: 36, iconSize: 17, tooltip: 'Smaller text', onTap: () => setState(() => _fontSize = (_fontSize - 1).clamp(13, 26))),
                  const SizedBox(width: 4),
                  GlassIconButton(icon: Icons.text_increase_rounded, size: 36, iconSize: 17, tooltip: 'Larger text', onTap: () => setState(() => _fontSize = (_fontSize + 1).clamp(13, 26))),
                ],
              ),
            ),
            Expanded(child: _buildBody(colors)),
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, bottomInset + 10),
              decoration: BoxDecoration(
                color: colors.bgSoft.withValues(alpha: 0.92),
                border: Border(top: BorderSide(color: colors.line)),
              ),
              child: Row(
                children: [
                  _NavButton(label: 'Previous', icon: Icons.chevron_left_rounded, onTap: _index > 0 ? () => _loadChapter(_index - 1) : null),
                  const Spacer(),
                  Text('${_index + 1} / ${widget.chapters.length}', style: context.texts.labelMedium?.copyWith(color: colors.muted)),
                  const Spacer(),
                  _NavButton(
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
    );
  }

  Widget _buildBody(PrahaColors colors) {
    if (_loading) return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    if (_error != null) {
      return Center(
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
                GradientButton(label: 'Retry', icon: Icons.refresh_rounded, height: 44, onTap: () => _loadChapter(_index)),
              ],
            ),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 36),
      itemCount: _blocks.length,
      itemBuilder: (context, index) {
        final block = _blocks[index];
        if (block.level > 0) {
          final size = _fontSize + (block.level == 1 ? 7 : block.level == 2 ? 4 : 2);
          return Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 8),
            child: Text(
              block.text,
              style: context.texts.titleLarge?.copyWith(fontSize: size, height: 1.3, fontWeight: FontWeight.w800),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            block.text,
            style: context.texts.bodyLarge?.copyWith(fontSize: _fontSize, height: 1.62, color: colors.text.withValues(alpha: 0.92)),
          ),
        );
      },
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.label, required this.icon, this.onTap, this.trailingIcon = false});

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
