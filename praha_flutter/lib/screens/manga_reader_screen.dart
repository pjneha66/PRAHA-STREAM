import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../services/manga_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/shimmer.dart';

/// The full-page manga reader: vertical page stack with a chapter switcher.
/// Pages load lazily as they scroll into view and progress is kept on the
/// device so the Continue shelf knows where you stopped.
class MangaReaderScreen extends StatefulWidget {
  const MangaReaderScreen({super.key, required this.detail, this.startIndex = 0});

  final MangaDetailResult detail;
  final int startIndex;

  @override
  State<MangaReaderScreen> createState() => _MangaReaderScreenState();
}

class _MangaReaderScreenState extends State<MangaReaderScreen> {
  final MangaService _service = MangaService();
  final ScrollController _scroll = ScrollController();

  late int _index = 0;
  List<String> _pages = const [];
  bool _loading = true;
  String? _error;
  bool _showOverlay = true;
  int _token = 0;

  List<MangaChapter> get _chapters => widget.detail.chapters;

  @override
  void initState() {
    super.initState();
    _index = _chapters.isEmpty ? 0 : widget.startIndex.clamp(0, _chapters.length - 1);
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
    if (_chapters.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'This title has no readable chapters.';
      });
      return;
    }
    final clamped = index.clamp(0, _chapters.length - 1);
    final token = ++_token;
    setState(() {
      _index = clamped;
      _loading = true;
      _error = null;
      _pages = const [];
    });
    try {
      final chapter = _chapters[clamped];
      final pages = await _service.pages(chapter.id);
      if (!mounted || token != _token) return;
      setState(() {
        _pages = pages;
        _loading = false;
      });
      final app = context.read<AppState>();
      app.recordMangaRead(RecentManga(
        mangaId: widget.detail.info.id,
        title: widget.detail.info.title,
        chapterId: chapter.id,
        chapterTitle: chapter.title,
        coverUrl: widget.detail.info.coverUrl,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ));
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = error is MangaException ? error.message : 'These pages could not be loaded.';
      });
    }
  }

  void _toggleOverlay() => setState(() => _showOverlay = !_showOverlay);

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final chapter = _chapters.isEmpty ? null : _chapters[_index];
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _toggleOverlay,
            child: _buildPages(colors, topInset),
          ),
          if (_loading) const Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
          if (_error != null && !_loading) _buildError(colors),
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
                              Text(
                                chapter?.title ?? widget.detail.info.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.texts.titleSmall?.copyWith(color: Colors.white, fontSize: 13),
                              ),
                              Text(
                                '${widget.detail.info.title} · ${_index + 1}/${_chapters.length}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.texts.labelSmall?.copyWith(color: Colors.white60, fontSize: 10.5),
                              ),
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
                          _ChapterNav(
                            label: 'Previous',
                            icon: Icons.chevron_left_rounded,
                            onTap: _index > 0 ? () => _loadChapter(_index - 1) : null,
                          ),
                          const Spacer(),
                          Text(
                            '${_index + 1} / ${_chapters.length}',
                            style: context.texts.labelMedium?.copyWith(color: Colors.white),
                          ),
                          const Spacer(),
                          _ChapterNav(
                            label: 'Next',
                            icon: Icons.chevron_right_rounded,
                            trailingIcon: true,
                            onTap: _index < _chapters.length - 1 ? () => _loadChapter(_index + 1) : null,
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

  Widget _buildPages(PrahaColors colors, double topInset) {
    if (_pages.isEmpty) return const SizedBox.expand();
    return ListView.builder(
      controller: _scroll,
      padding: EdgeInsets.only(top: topInset + 2, bottom: 90),
      itemCount: _pages.length,
      itemBuilder: (context, index) {
        final url = _pages[index];
        return Image.network(
          url,
          fit: BoxFit.fitWidth,
          width: double.infinity,
          gaplessPlayback: true,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return const AspectRatio(aspectRatio: 0.68, child: ShimmerBox(radius: 0));
          },
          errorBuilder: (context, error, stack) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            child: Column(
              children: [
                Icon(Icons.broken_image_outlined, color: colors.muted, size: 28),
                const SizedBox(height: 8),
                Text(
                  'Page ${index + 1} couldn’t load.',
                  style: context.texts.bodySmall?.copyWith(color: colors.muted),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildError(PrahaColors colors) {
    return Center(
      child: SingleChildScrollView(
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
    );
  }
}

class _ChapterNav extends StatelessWidget {
  const _ChapterNav({required this.label, required this.icon, this.onTap, this.trailingIcon = false});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool trailingIcon;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final content = [
      if (!trailingIcon) Icon(icon, size: 18, color: onTap == null ? colors.mutedDim : colors.text),
      Text(
        label,
        style: context.texts.labelMedium?.copyWith(color: onTap == null ? colors.mutedDim : colors.text, fontSize: 12),
      ),
      if (trailingIcon) Icon(icon, size: 18, color: onTap == null ? colors.mutedDim : colors.text),
    ];
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: colors.surfaceHigh.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: colors.lineStrong),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: content),
      ),
    );
  }
}
