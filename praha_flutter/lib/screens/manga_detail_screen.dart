import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../navigation.dart';
import '../services/app_state.dart';
import '../services/manga_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';
import 'manga_reader_screen.dart';

/// One MangaDex title: cover, details and every chapter MangaDex lists.
class MangaDetailScreen extends StatefulWidget {
  const MangaDetailScreen({super.key, required this.title});

  final MangaTitle title;

  @override
  State<MangaDetailScreen> createState() => _MangaDetailScreenState();
}

class _MangaDetailScreenState extends State<MangaDetailScreen> {
  final MangaService _service = MangaService();
  MangaDetailResult? _detail;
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
    try {
      final detail = await _service.detail(widget.title.id);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is MangaException ? error.message : 'This title could not be loaded.';
      });
    }
  }

  void _openReader(int index) {
    final detail = _detail;
    if (detail == null || detail.chapters.isEmpty) return;
    final app = context.read<AppState>();
    final chapter = detail.chapters[index];
    app.recordMangaRead(RecentManga(
      mangaId: detail.info.id,
      title: detail.info.title,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      coverUrl: detail.info.coverUrl,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ));
    Navigator.of(context).push(prahaRoute(MangaReaderScreen(detail: detail, startIndex: index)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final info = _detail?.info ?? widget.title;
    final chapters = _detail?.chapters ?? const <MangaChapter>[];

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
                  Expanded(
                    child: Text(info.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge),
                  ),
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
                        child: RemoteImage(url: info.coverUrl ?? '', fallbackIcon: Icons.menu_book_rounded),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(info.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 17.5)),
                          if ((_detail?.author ?? '').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(_detail!.author!, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if ((info.year ?? '').isNotEmpty) MetaTag(label: info.year!),
                              if ((info.status ?? '').isNotEmpty) MetaTag(label: info.status!),
                              if (chapters.isNotEmpty) MetaTag(label: '${chapters.length} chapters'),
                            ],
                          ),
                          if (info.genres.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [for (final genre in info.genres.take(6)) MetaTag(label: genre)],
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
          if (info.summary.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 0),
                child: Text(info.summary, style: context.texts.bodyMedium?.copyWith(height: 1.5)),
              ),
            ),
          if (_loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, 22, PrahaSpace.pageH, 0),
                child: Column(
                  children: [
                    ShimmerBox(height: 52, radius: 16),
                    SizedBox(height: 10),
                    ShimmerBox(height: 52, radius: 16),
                    SizedBox(height: 10),
                    ShimmerBox(height: 52, radius: 16),
                  ],
                ),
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
            if (chapters.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                  child: Text('No readable chapters listed in English.', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim)),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 40),
                sliver: SliverList.builder(
                  itemCount: chapters.length,
                  itemBuilder: (context, index) {
                    final chapter = chapters[index];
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
                              child: Text(chapter.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                            ),
                            Icon(Icons.chevron_right_rounded, color: colors.mutedDim, size: 20),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}
