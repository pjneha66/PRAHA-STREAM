import 'package:material_ui/material_ui.dart';

import '../services/eco_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'ecosystems_screen.dart';

/// Manga through the installed reading extensions (AnymeX manga modules and
/// Sora manga modules): browse or search a source, open a title's chapters and
/// read its page images.
class EcoMangaScreen extends StatefulWidget {
  const EcoMangaScreen({super.key});

  @override
  State<EcoMangaScreen> createState() => _EcoMangaScreenState();
}

class _EcoMangaScreenState extends State<EcoMangaScreen> {
  final TextEditingController _search = TextEditingController();
  List<EcoExtension> _extensions = const [];
  EcoExtension? _active;
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    List<EcoExtension> list = const [];
    try {
      list = await EcoService.readingList('manga');
    } catch (_) {
      list = const [];
    }
    if (!mounted) return;
    final active = list.isEmpty ? null : list.first;
    setState(() {
      _extensions = list;
      _active = active;
      _loading = false;
    });
    if (active != null) await _run();
  }

  Future<void> _run() async {
    final extension = _active;
    if (extension == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await EcoService.mangaCatalog(extension, _search.text.trim(), 1);
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _busy = false;
        if (result.items.isEmpty) _error = 'No titles returned by ${extension.name}.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _items = const [];
        _error = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  void _open(Map<String, dynamic> item) {
    final extension = _active;
    if (extension == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EcoMangaDetailScreen(extension: extension, item: item),
    ));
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
                        Text('Manga extensions', style: context.texts.headlineMedium?.copyWith(fontSize: 23)),
                        Text('AnymeX manga & Sora manga modules', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)))
            else if (_extensions.isEmpty)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 30),
                  children: [
                    EmptyState(
                      icon: Icons.auto_stories_rounded,
                      title: 'No manga extensions installed',
                      message: 'Install an AnymeX manga or Sora manga module to browse its catalogue here.',
                      action: GradientButton(
                        label: 'Manage sources',
                        icon: Icons.extension_rounded,
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EcosystemsScreen()));
                          if (mounted) _load();
                        },
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              SizedBox(
                height: 46,
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                  scrollDirection: Axis.horizontal,
                  itemCount: _extensions.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final entry = _extensions[index];
                    return AuroraChip(
                      label: entry.name,
                      selected: entry.key == _active?.key,
                      onTap: () {
                        setState(() {
                          _active = entry;
                          _items = const [];
                        });
                        _run();
                      },
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                child: GlassCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  radius: 16,
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 18, color: colors.mutedDim),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _search,
                          onSubmitted: (_) => _run(),
                          style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: 'Search ${_active?.name ?? 'this source'}',
                            hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 12.5),
                          ),
                        ),
                      ),
                      if (_busy)
                        const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      else
                        TextButton(onPressed: _run, child: const Text('Search')),
                    ],
                  ),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger, fontSize: 12)),
                  ),
                ),
              Expanded(
                child: _busy && _items.isEmpty
                    ? const Padding(padding: EdgeInsets.only(top: 18), child: ShimmerBox(height: 160, radius: 22))
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 10,
                          childAspectRatio: 0.56,
                        ),
                        itemCount: _items.length,
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          final cover = '${item['coverNormal'] ?? item['coverSmall'] ?? ''}';
                          return Reveal(
                            index: index > 8 ? 8 : index,
                            offsetY: 10,
                            child: Pressable(
                              onTap: () => _open(item),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(14),
                                      child: RemoteImage(url: cover, fallbackIcon: Icons.auto_stories_rounded),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text('${item['title'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.labelMedium?.copyWith(fontSize: 11.5)),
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
      ),
    );
  }
}

class EcoMangaDetailScreen extends StatefulWidget {
  const EcoMangaDetailScreen({super.key, required this.extension, required this.item});

  final EcoExtension extension;
  final Map<String, dynamic> item;

  @override
  State<EcoMangaDetailScreen> createState() => _EcoMangaDetailScreenState();
}

class _EcoMangaDetailScreenState extends State<EcoMangaDetailScreen> {
  Map<String, dynamic> _item = const {};
  List<Map<String, dynamic>> _chapters = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await EcoService.mangaDetail(widget.extension, _item);
      final chapters = await EcoService.mangaChapters(widget.extension, detail);
      if (!mounted) return;
      setState(() {
        _item = {..._item, ...detail};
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

  void _openChapter(int index) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EcoMangaReaderScreen(
        extension: widget.extension,
        item: _item,
        chapters: _chapters,
        startIndex: index,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final cover = '${_item['coverNormal'] ?? _item['coverSmall'] ?? ''}';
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
                  Expanded(child: Text('${_item['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge)),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 0),
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                radius: 22,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(width: 104, height: 156, child: RemoteImage(url: cover, fallbackIcon: Icons.auto_stories_rounded)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${_item['title'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 17.5)),
                          if ('${_item['synopsis'] ?? ''}'.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text('${_item['synopsis']}', maxLines: 6, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                          ],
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
                    onTap: () => _openChapter(index),
                    child: Row(
                      children: [
                        Icon(Icons.menu_book_rounded, size: 18, color: colors.accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('${_chapters[index]['name'] ?? 'Chapter'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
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

class EcoMangaReaderScreen extends StatefulWidget {
  const EcoMangaReaderScreen({
    super.key,
    required this.extension,
    required this.item,
    required this.chapters,
    required this.startIndex,
  });

  final EcoExtension extension;
  final Map<String, dynamic> item;
  final List<Map<String, dynamic>> chapters;
  final int startIndex;

  @override
  State<EcoMangaReaderScreen> createState() => _EcoMangaReaderScreenState();
}

class _EcoMangaReaderScreenState extends State<EcoMangaReaderScreen> {
  late int _index;
  List<String> _pages = const [];
  bool _loading = true;
  String? _error;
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
        _error = 'This title has no readable chapters.';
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
      final pages = await EcoService.mangaPages(widget.extension, widget.item, widget.chapters[clamped]);
      if (!mounted || token != _token) return;
      setState(() {
        _pages = pages;
        _loading = false;
        if (pages.isEmpty) _error = 'This chapter has no page images.';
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
              padding: EdgeInsets.fromLTRB(8, topInset > 0 ? 6 : 12, 8, 6),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, size: 38, iconSize: 18, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${chapter?['name'] ?? 'Chapter'} · ${_index + 1}/${widget.chapters.length}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.texts.titleSmall?.copyWith(fontSize: 13),
                    ),
                  ),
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
                              title: 'Chapter couldn’t load',
                              message: _error!,
                              action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: () => _load(_index)),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          itemCount: _pages.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 4),
                          itemBuilder: (context, index) => RemoteImage(
                            url: _pages[index],
                            fit: BoxFit.fitWidth,
                            fallbackIcon: Icons.image_rounded,
                          ),
                        ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset + 8),
              decoration: BoxDecoration(
                color: colors.bgSoft.withValues(alpha: 0.92),
                border: Border(top: BorderSide(color: colors.line)),
              ),
              child: Row(
                children: [
                  Pressable(
                    onTap: _index > 0 ? () => _load(_index - 1) : null,
                    child: Icon(Icons.chevron_left_rounded, size: 26, color: _index > 0 ? colors.text : colors.mutedDim),
                  ),
                  const Spacer(),
                  Text('${_index + 1} / ${widget.chapters.length}', style: context.texts.labelMedium?.copyWith(color: colors.muted)),
                  const Spacer(),
                  Pressable(
                    onTap: _index < widget.chapters.length - 1 ? () => _load(_index + 1) : null,
                    child: Icon(Icons.chevron_right_rounded, size: 26, color: _index < widget.chapters.length - 1 ? colors.text : colors.mutedDim),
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
