import 'package:material_ui/material_ui.dart';

import '../services/eco_service.dart';
import '../services/novel_builtin_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/paragraph_reader.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';

/// One built-in novel (ReadNovelFull, The Wandering Inn, Standard Ebooks,
/// Novgo): its chapter list, paged where the source pages it.
class BuiltinNovelDetailScreen extends StatefulWidget {
  const BuiltinNovelDetailScreen({super.key, required this.novel, required this.sourceLabel});

  final BuiltinNovel novel;
  final String sourceLabel;

  @override
  State<BuiltinNovelDetailScreen> createState() => _BuiltinNovelDetailScreenState();
}

class _BuiltinNovelDetailScreenState extends State<BuiltinNovelDetailScreen> {
  final List<BuiltinNovelChapter> _chapters = [];
  int _pageCount = 1;
  int _page = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(1));
  }

  Future<void> _load(int page) async {
    setState(() {
      if (page == 1) _loading = true;
      _error = null;
    });
    try {
      final result = await NovelBuiltinService.chapters(widget.novel, page);
      if (!mounted) return;
      setState(() {
        final known = _chapters.map((chapter) => chapter.url).toSet();
        for (final chapter in result.items) {
          if (known.add(chapter.url)) _chapters.add(chapter);
        }
        _pageCount = result.pageCount;
        _page = page;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _pageCount) return;
    setState(() => _loadingMore = true);
    await _load(_page + 1);
    if (mounted) setState(() => _loadingMore = false);
  }

  void _open(int index) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => BuiltinNovelReaderScreen(
        novel: widget.novel,
        chapters: List<BuiltinNovelChapter>.from(_chapters),
        startIndex: index,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final novel = widget.novel;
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
                  Expanded(child: Text(novel.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge)),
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
                        child: RemoteImage(url: novel.cover ?? '', fallbackIcon: Icons.menu_book_rounded),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(novel.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 17.5)),
                          if ((novel.author ?? '').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(novel.author!, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              MetaTag(label: widget.sourceLabel),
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
                  action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: () => _load(1)),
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
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 12),
              sliver: SliverList.builder(
                itemCount: _chapters.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    radius: 16,
                    onTap: () => _open(index),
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
            if (_page < _pageCount)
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
                    onTap: _loadingMore ? null : _loadMore,
                  ),
                ),
              )
            else
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ],
      ),
    );
  }
}

/// The reader for a built-in novel: paragraphs with prev/next chapter and the
/// remembered place inside each chapter.
class BuiltinNovelReaderScreen extends StatefulWidget {
  const BuiltinNovelReaderScreen({
    super.key,
    required this.novel,
    required this.chapters,
    required this.startIndex,
  });

  final BuiltinNovel novel;
  final List<BuiltinNovelChapter> chapters;
  final int startIndex;

  @override
  State<BuiltinNovelReaderScreen> createState() => _BuiltinNovelReaderScreenState();
}

class _BuiltinNovelReaderScreenState extends State<BuiltinNovelReaderScreen> {
  late int _index;
  List<String> _paragraphs = const [];
  bool _loading = true;
  String? _error;
  double _fontSize = 17;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _index = widget.chapters.isEmpty ? 0 : widget.startIndex.clamp(0, widget.chapters.length - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(_index);
    });
  }

  Future<void> _load(int index) async {
    if (widget.chapters.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'This novel has no chapters.';
      });
      return;
    }
    final clamped = index.clamp(0, widget.chapters.length - 1);
    final token = ++_token;
    setState(() {
      _index = clamped;
      _loading = true;
      _error = null;
      _paragraphs = const [];
    });
    try {
      final text = await NovelBuiltinService.text(widget.chapters[clamped]);
      if (!mounted || token != _token) return;
      setState(() {
        _paragraphs = text;
        _loading = false;
        if (text.isEmpty) _error = 'This chapter came back empty.';
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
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
                        Text(chapter?.title ?? widget.novel.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                        Text('${widget.novel.title} · ${_index + 1}/${widget.chapters.length}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.muted, fontSize: 10.5)),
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
                  _NavButton(label: 'Previous', icon: Icons.chevron_left_rounded, onTap: _index > 0 ? () => _load(_index - 1) : null),
                  const Spacer(),
                  Text('${_index + 1} / ${widget.chapters.length}', style: context.texts.labelMedium?.copyWith(color: colors.muted)),
                  const Spacer(),
                  _NavButton(label: 'Next', icon: Icons.chevron_right_rounded, trailingIcon: true, onTap: _index < widget.chapters.length - 1 ? () => _load(_index + 1) : null),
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
                GradientButton(label: 'Retry', icon: Icons.refresh_rounded, height: 44, onTap: () => _load(_index)),
              ],
            ),
          ),
        ),
      );
    }
    final chapter = widget.chapters[_index];
    return ParagraphReaderView(
      key: ValueKey('builtin:${chapter.url}'),
      novelKey: widget.novel.url,
      chapterKey: chapter.url,
      paragraphs: _paragraphs,
      fontSize: _fontSize,
    );
  }
}

// ── Ecosystem novels (Sora novel modules) ────────────────────────────────────

/// One novel from an installed Sora novel module.
class EcoNovelDetailScreen extends StatefulWidget {
  const EcoNovelDetailScreen({super.key, required this.extension, required this.novel});

  final EcoExtension extension;
  final Map<String, dynamic> novel;

  @override
  State<EcoNovelDetailScreen> createState() => _EcoNovelDetailScreenState();
}

class _EcoNovelDetailScreenState extends State<EcoNovelDetailScreen> {
  List<Map<String, dynamic>> _chapters = const [];
  bool _loading = true;
  String? _error;

  String get _ownId => '${widget.novel['url'] ?? ''}';
  String get _title => '${widget.novel['title'] ?? 'Novel'}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final chapters = await EcoService.novelChapters(widget.extension, _ownId);
      if (!mounted) return;
      setState(() {
        _chapters = chapters;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  void _open(int index) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EcoNovelReaderScreen(
        extension: widget.extension,
        novelKey: 'eco:${widget.extension.key}:$_ownId',
        novelTitle: _title,
        chapters: _chapters,
        startIndex: index,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final cover = '${widget.novel['cover'] ?? ''}';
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
                  Expanded(child: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge)),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 96,
                      height: 144,
                      child: RemoteImage(url: cover, fallbackIcon: Icons.menu_book_rounded),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_title, style: context.texts.titleLarge?.copyWith(fontSize: 18)),
                        const SizedBox(height: 8),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          MetaTag(label: widget.extension.name),
                          if (_chapters.isNotEmpty) MetaTag(label: '${_chapters.length} chapters'),
                        ]),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, 22, PrahaSpace.pageH, 0),
                child: ShimmerBox(height: 120, radius: 16),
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
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 18, PrahaSpace.pageH, 30),
              sliver: SliverList.builder(
                itemCount: _chapters.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    radius: 16,
                    onTap: () => _open(index),
                    child: Row(
                      children: [
                        Icon(Icons.auto_stories_rounded, size: 18, color: colors.accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('${_chapters[index]['title'] ?? 'Chapter'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                        ),
                        Icon(Icons.chevron_right_rounded, color: colors.mutedDim, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class EcoNovelReaderScreen extends StatefulWidget {
  const EcoNovelReaderScreen({
    super.key,
    required this.extension,
    required this.novelKey,
    required this.novelTitle,
    required this.chapters,
    required this.startIndex,
  });

  final EcoExtension extension;
  final String novelKey;
  final String novelTitle;
  final List<Map<String, dynamic>> chapters;
  final int startIndex;

  @override
  State<EcoNovelReaderScreen> createState() => _EcoNovelReaderScreenState();
}

class _EcoNovelReaderScreenState extends State<EcoNovelReaderScreen> {
  late int _index;
  List<String> _paragraphs = const [];
  bool _loading = true;
  String? _error;
  double _fontSize = 17;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _index = widget.chapters.isEmpty ? 0 : widget.startIndex.clamp(0, widget.chapters.length - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(_index);
    });
  }

  Future<void> _load(int index) async {
    if (widget.chapters.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'This novel has no chapters.';
      });
      return;
    }
    final clamped = index.clamp(0, widget.chapters.length - 1);
    final token = ++_token;
    setState(() {
      _index = clamped;
      _loading = true;
      _error = null;
      _paragraphs = const [];
    });
    try {
      final text = await EcoService.novelText(widget.extension, '${widget.chapters[clamped]['url'] ?? ''}');
      if (!mounted || token != _token) return;
      setState(() {
        _paragraphs = text;
        _loading = false;
        if (text.isEmpty) _error = 'This chapter came back empty.';
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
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
                        Text('${chapter?['title'] ?? widget.novelTitle}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                        Text('${widget.novelTitle} · ${_index + 1}/${widget.chapters.length}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.muted, fontSize: 10.5)),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.text_decrease_rounded, size: 36, iconSize: 17, tooltip: 'Smaller text', onTap: () => setState(() => _fontSize = (_fontSize - 1).clamp(13, 26))),
                  const SizedBox(width: 4),
                  GlassIconButton(icon: Icons.text_increase_rounded, size: 36, iconSize: 17, tooltip: 'Larger text', onTap: () => setState(() => _fontSize = (_fontSize + 1).clamp(13, 26))),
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
                                  GradientButton(label: 'Retry', icon: Icons.refresh_rounded, height: 44, onTap: () => _load(_index)),
                                ],
                              ),
                            ),
                          ),
                        )
                      : ParagraphReaderView(
                          key: ValueKey('eco:${widget.extension.key}:${chapter?['url'] ?? ''}'),
                          novelKey: widget.novelKey,
                          chapterKey: '${chapter?['url'] ?? ''}',
                          paragraphs: _paragraphs,
                          fontSize: _fontSize,
                        ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, bottomInset + 10),
              decoration: BoxDecoration(
                color: colors.bgSoft.withValues(alpha: 0.92),
                border: Border(top: BorderSide(color: colors.line)),
              ),
              child: Row(
                children: [
                  _NavButton(label: 'Previous', icon: Icons.chevron_left_rounded, onTap: _index > 0 ? () => _load(_index - 1) : null),
                  const Spacer(),
                  Text('${_index + 1} / ${widget.chapters.length}', style: context.texts.labelMedium?.copyWith(color: colors.muted)),
                  const Spacer(),
                  _NavButton(label: 'Next', icon: Icons.chevron_right_rounded, trailingIcon: true, onTap: _index < widget.chapters.length - 1 ? () => _load(_index + 1) : null),
                ],
              ),
            ),
          ],
        ),
      ),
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
