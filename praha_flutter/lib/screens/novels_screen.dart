import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../navigation.dart';
import '../services/novel_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'novel_detail_screen.dart';

/// Novels — LNReader-compatible plugin repositories, run in the QuickJS
/// sandbox: browse popular/latest, search, read chapters with prev/next and a
/// Continue reading shelf.
class NovelsScreen extends StatefulWidget {
  const NovelsScreen({super.key});

  @override
  State<NovelsScreen> createState() => _NovelsScreenState();
}

class _NovelsScreenState extends State<NovelsScreen> {
  final NovelService _service = NovelService();
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  List<NovelPluginRepository> _repos = const [];
  List<NovelPluginEntry> _plugins = const [];
  List<NovelRecent> _recent = const [];
  NovelPluginEntry? _plugin;
  List<NovelBook> _books = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _latest = false;
  String _query = '';
  int _page = 1;
  String? _error;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadSources();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _service.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadSources() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final repos = await _service.loadRepositories();
    final plugins = [for (final repo in repos) ...repo.plugins];
    final recent = await _service.recent();
    if (!mounted) return;
    NovelPluginEntry? selected = _plugin;
    if (selected == null || !plugins.any((plugin) => plugin.url == selected!.url)) {
      selected = plugins.isEmpty ? null : plugins.first;
    }
    setState(() {
      _repos = repos;
      _plugins = plugins;
      _recent = recent;
      _plugin = selected;
      _loading = false;
      _books = const [];
      _page = 1;
    });
    if (selected != null) await _loadBooks(reset: true);
  }

  Future<void> _loadBooks({required bool reset}) async {
    final plugin = _plugin;
    if (plugin == null) return;
    final token = ++_token;
    final page = reset ? 1 : _page + 1;
    setState(() {
      if (reset) {
        _loading = true;
        _error = null;
        _books = const [];
      } else {
        _loadingMore = true;
      }
    });
    try {
      final books = _query.isEmpty
          ? await _service.popularNovels(plugin, page: page, latest: _latest)
          : await _service.searchNovels(plugin, _query, page: page);
      if (!mounted || token != _token) return;
      setState(() {
        if (reset) {
          _books = books;
          _page = 1;
        } else {
          _books = [..._books, ...books];
          _page = page;
        }
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (reset) _error = error is NovelException ? error.message : '${plugin.name} could not be reached.';
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      _query = _search.text.trim();
      _loadBooks(reset: true);
    });
    setState(() {});
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    _query = '';
    _loadBooks(reset: true);
  }

  void _setMode({required bool latest}) {
    if (_latest == latest) return;
    setState(() => _latest = latest);
    _loadBooks(reset: true);
  }

  Future<void> _addRepository() async {
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return AlertDialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Add novel repository', style: context.texts.titleLarge?.copyWith(fontSize: 19)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paste the address of an LNReader-compatible plugins.json. Its scripts run in a sandbox with one way out for requests.',
                style: context.texts.bodySmall?.copyWith(color: colors.muted, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: colors.bgSoft,
                  hintText: 'https://…/plugins.json',
                  hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Cancel', style: context.texts.labelLarge?.copyWith(color: colors.muted))),
            TextButton(onPressed: () => Navigator.of(context).pop(controller.text.trim()), child: Text('Add', style: context.texts.labelLarge?.copyWith(color: colors.accent))),
          ],
        );
      },
    );
    controller.dispose();
    if (url == null || url.isEmpty || !mounted) return;
    try {
      await _service.loadRepository(url);
      await _service.addRepository(url);
      await _loadSources();
    } on NovelException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That repository could not be loaded.')));
    }
  }

  Future<void> _manageRepositories() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(width: 42, height: 4, decoration: BoxDecoration(color: context.praha.mutedDim.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(99))),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                child: Row(
                  children: [
                    Expanded(child: Text('Repositories', style: context.texts.titleLarge)),
                    GlassIconButton(icon: Icons.close_rounded, size: 34, iconSize: 16, onTap: () => Navigator.of(context).pop()),
                  ],
                ),
              ),
              Expanded(
                child: _repos.isEmpty
                    ? Center(child: Text('No repository added yet.', style: context.texts.bodySmall?.copyWith(color: context.praha.muted)))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                        itemCount: _repos.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final repo = _repos[index];
                          return GlassCard(
                            padding: const EdgeInsets.all(12),
                            radius: 16,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(repo.repoUrl, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(fontSize: 10.5)),
                                      const SizedBox(height: 4),
                                      Text('${repo.plugins.length} plugin${repo.plugins.length == 1 ? '' : 's'}', style: context.texts.bodySmall?.copyWith(color: context.praha.muted)),
                                    ],
                                  ),
                                ),
                                GlassIconButton(
                                  icon: Icons.delete_outline_rounded,
                                  size: 34,
                                  iconSize: 16,
                                  tooltip: 'Remove',
                                  onTap: () async {
                                    await _service.removeRepository(repo.repoUrl);
                                    if (context.mounted) {
                                      Navigator.of(context).pop();
                                      _loadSources();
                                    }
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickPlugin() async {
    final picked = await showModalBottomSheet<NovelPluginEntry>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => _PluginPickerSheet(plugins: _plugins, selectedUrl: _plugin?.url),
    );
    if (picked == null || !mounted) return;
    if (picked.url == _plugin?.url) return;
    setState(() => _plugin = picked);
    _loadBooks(reset: true);
  }

  void _openBook(NovelBook book, {String? initialChapterPath}) {
    final plugin = _plugin;
    if (plugin == null) return;
    Navigator.of(context)
        .push(prahaRoute(NovelDetailScreen(plugin: plugin, book: book, initialChapterPath: initialChapterPath)))
        .then((_) => _refreshRecent());
  }

  Future<void> _refreshRecent() async {
    final recent = await _service.recent();
    if (mounted) setState(() => _recent = recent);
  }

  void _openRecent(NovelRecent recent) {
    final plugin = _plugins.where((entry) => entry.url == recent.pluginUrl).firstOrNull;
    if (plugin == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Add the repository this book came from again to continue it.')));
      return;
    }
    setState(() => _plugin = plugin);
    _openBook(recent.book, initialChapterPath: recent.chapterPath);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final hasMore = _books.length >= 20;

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
                        Text('Novels', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          _plugins.isEmpty
                              ? 'LNReader plugins in a sandbox'
                              : '${_plugin?.name ?? 'LNReader'} · ${_plugins.length} plugin${_plugins.length == 1 ? '' : 's'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.folder_open_rounded, size: 38, iconSize: 17, tooltip: 'Repositories', onTap: _manageRepositories),
                  const SizedBox(width: 6),
                  GlassIconButton(icon: Icons.add_rounded, size: 38, iconSize: 19, tooltip: 'Add repository', onTap: _addRepository),
                ],
              ),
            ),
            if (_plugins.isNotEmpty) ...[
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
                            hintText: 'Search ${_plugin?.name ?? 'novels'}',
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
                    AuroraChip(label: _plugin?.name ?? 'Source', icon: Icons.tune_rounded, selected: true, onTap: _pickPlugin),
                    const SizedBox(width: 8),
                    AuroraChip(label: 'Popular', icon: Icons.local_fire_department_rounded, selected: !_latest, onTap: () => _setMode(latest: false)),
                    const SizedBox(width: 8),
                    AuroraChip(label: 'Latest', icon: Icons.bolt_rounded, selected: _latest, onTap: () => _setMode(latest: true)),
                  ],
                ),
              ),
            ],
            Expanded(child: _buildBody(colors, hasMore)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PrahaColors colors, bool hasMore) {
    if (_loading && _books.isEmpty) {
      return const Padding(padding: EdgeInsets.only(top: 10), child: SkeletonGrid(count: 9));
    }
    if (_loading && _plugins.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }
    if (_plugins.isEmpty) {
      return EmptyState(
        icon: Icons.menu_book_rounded,
        title: 'No novel plugins yet',
        message: 'Add an LNReader-compatible repository (its plugins.json) and its plugins appear here — popular, search and chapter reading run in the JS sandbox.',
        action: GradientButton(label: 'Add repository', icon: Icons.add_rounded, onTap: _addRepository),
      );
    }
    if (_error != null && _books.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: '${_plugin?.name ?? 'The plugin'} couldn’t load',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: () => _loadBooks(reset: true)),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 30),
      children: [
        if (_query.isEmpty && _latest == false && _recent.isNotEmpty)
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
                    itemCount: _recent.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final recent = _recent[index];
                      return SizedBox(
                        width: 96,
                        child: Pressable(
                          onTap: () => _openRecent(recent),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AspectRatio(
                                aspectRatio: 2 / 3,
                                child: RemoteImage(url: recent.book.cover ?? '', radius: BorderRadius.circular(14), fallbackIcon: Icons.menu_book_rounded),
                              ),
                              const SizedBox(height: 6),
                              Text(recent.book.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.text, fontSize: 10.5)),
                              Text(recent.chapterName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 9.5)),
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
        if (_books.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 0),
            child: EmptyState(
              icon: Icons.search_off_rounded,
              title: _query.isEmpty ? 'No books listed' : 'No matches for “$_query”',
              message: _query.isEmpty ? 'Try Latest, or another plugin.' : 'Try a shorter title or another source.',
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
            gridDelegate: posterGridDelegate,
            itemCount: _books.length,
            itemBuilder: (context, index) {
              final book = _books[index];
              return Reveal(
                index: index > 10 ? 10 : index,
                offsetY: 12,
                child: Pressable(
                  onTap: () => _openBook(book),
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
                          child: RemoteImage(url: book.cover ?? '', radius: BorderRadius.circular(17), fallbackIcon: Icons.menu_book_rounded),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(book.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.4, height: 1.25)),
                    ],
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 14),
        if (hasMore && _query.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
            child: GradientButton(
              label: _loadingMore ? 'Loading…' : 'Load more',
              icon: Icons.expand_more_rounded,
              muted: true,
              expand: true,
              height: 46,
              busy: _loadingMore,
              onTap: _loadingMore ? null : () => _loadBooks(reset: false),
            ),
          ),
      ],
    );
  }
}

class _PluginPickerSheet extends StatefulWidget {
  const _PluginPickerSheet({required this.plugins, this.selectedUrl});
  final List<NovelPluginEntry> plugins;
  final String? selectedUrl;

  @override
  State<_PluginPickerSheet> createState() => _PluginPickerSheetState();
}

class _PluginPickerSheetState extends State<_PluginPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final plugins = widget.plugins
        .where((plugin) =>
            _query.isEmpty ||
            plugin.name.toLowerCase().contains(_query.toLowerCase()) ||
            (plugin.lang ?? '').toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 42, height: 4, decoration: BoxDecoration(color: colors.mutedDim.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(99))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(child: Text('Novel source', style: context.texts.titleLarge)),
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
                  hintText: 'Filter plugins',
                  hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.line)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.line)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                children: [
                  for (final plugin in plugins)
                    Pressable(
                      onTap: () => Navigator.of(context).pop(plugin),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: plugin.url == widget.selectedUrl ? colors.accent.withValues(alpha: 0.14) : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    plugin.name,
                                    style: context.texts.titleSmall?.copyWith(
                                      fontSize: 13,
                                      color: plugin.url == widget.selectedUrl ? colors.accent : colors.text,
                                    ),
                                  ),
                                  Text(
                                    [if ((plugin.lang ?? '').isNotEmpty) plugin.lang!, if (plugin.site.isNotEmpty) plugin.site].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.2),
                                  ),
                                ],
                              ),
                            ),
                            if (plugin.url == widget.selectedUrl) Icon(Icons.check_circle_rounded, color: colors.accent, size: 18),
                          ],
                        ),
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
