import 'package:material_ui/material_ui.dart';

import '../services/comics_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';

/// One Comick series: its cover and every chapter the aggregator lists.
class ComicDetailScreen extends StatefulWidget {
  const ComicDetailScreen({super.key, required this.series});
  final ComickSeries series;

  @override
  State<ComicDetailScreen> createState() => _ComicDetailScreenState();
}

class _ComicDetailScreenState extends State<ComicDetailScreen> {
  final ComicsService _service = ComicsService();
  List<ComickChapter> _chapters = const [];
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
    _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final chapters = await _service.chapters(widget.series.url);
    if (!mounted) return;
    setState(() {
      _chapters = chapters;
      _loading = false;
      if (chapters.isEmpty) _error = 'This source listed no readable chapters for that series.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final series = widget.series;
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
                  Expanded(child: Text(series.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge)),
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
                        child: RemoteImage(url: series.cover ?? '', fallbackIcon: Icons.auto_stories_rounded),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(series.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 17.5)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              MetaTag(label: series.sourceLabel),
                              if (series.latestChapter != null) MetaTag(label: 'Latest ${series.latestChapter}'),
                              if (_chapters.isNotEmpty) MetaTag(label: '${_chapters.length} chapters'),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Comick gateway — pages are read straight from ${series.sourceLabel}.',
                            style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11, height: 1.4),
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
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => ComicReaderScreen(
                        chapters: _chapters,
                        startIndex: index,
                        seriesTitle: series.title,
                      ),
                    )),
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

/// The comic reader: vertical page stack, chapter switcher, and a retry when a
/// source asks for verification.
class ComicReaderScreen extends StatefulWidget {
  const ComicReaderScreen({super.key, required this.chapters, required this.startIndex, required this.seriesTitle});

  final List<ComickChapter> chapters;
  final int startIndex;
  final String seriesTitle;

  @override
  State<ComicReaderScreen> createState() => _ComicReaderScreenState();
}

class _ComicReaderScreenState extends State<ComicReaderScreen> {
  final ComicsService _service = ComicsService();
  final ScrollController _scroll = ScrollController();

  late int _index = 0;
  List<String> _pages = const [];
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
    _service.dispose();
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
      _pages = const [];
    });
    try {
      final pages = await _service.chapterImages(widget.chapters[clamped].url);
      if (!mounted || token != _token) return;
      setState(() {
        _pages = pages;
        _loading = false;
        if (pages.isEmpty) _error = 'This chapter listed no page images.';
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on ComicsException catch (error) {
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
            child: _pages.isEmpty
                ? const SizedBox.expand()
                : ListView.builder(
                    controller: _scroll,
                    padding: EdgeInsets.only(top: topInset + 2, bottom: 90),
                    itemCount: _pages.length,
                    itemBuilder: (context, index) => Image.network(
                      _pages[index],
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
                          _NavButton(label: 'Previous', icon: Icons.chevron_left_rounded, onTap: _index > 0 ? () => _loadChapter(_index - 1) : null),
                          const Spacer(),
                          Text('${_index + 1} / ${widget.chapters.length}', style: context.texts.labelMedium?.copyWith(color: Colors.white)),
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
          ),
        ],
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
