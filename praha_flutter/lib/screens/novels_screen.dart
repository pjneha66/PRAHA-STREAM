import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../navigation.dart';
import '../services/eco_service.dart';
import '../services/novel_builtin_service.dart';
import '../services/novel_service.dart';
import '../services/reading_extras.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/reading_source_directory.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'novel_detail_screen.dart';
import 'novel_extra_screens.dart';

const _posterGrid = SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: 3,
  mainAxisSpacing: 14,
  crossAxisSpacing: 12,
  childAspectRatio: 0.58,
);

/// Novels — the built-in readers (ReadNovelFull, The Wandering Inn, Standard
/// Ebooks, Novgo), installed Sora novel modules and LNReader-compatible plugin
/// repositories (run in the QuickJS sandbox): popular/latest, search, reading
/// with the place inside each chapter remembered, and a Continue shelf.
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
  Map<String, BuiltinNovelInfo> _builtins = const {};
  List<EcoExtension> _ecoNovels = const [];
  List<String> _disabled = const [];
  List<NovelRecent> _recent = const [];
  String _source = '';

  List<NovelBook> _books = const [];
  List<BuiltinNovel> _builtinItems = const [];
  List<Map<String, dynamic>> _ecoItems = const [];
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _latest = false;
  String _query = '';
  int _page = 1;
  String? _error;
  int _token = 0;

  NovelPluginEntry? get _plugin => _source.startsWith('plugin:')
      ? _plugins.where((plugin) => 'plugin:${plugin.url}' == _source).firstOrNull
      : null;

  EcoExtension? get _ecoExtension =>
      _source.startsWith('eco:') ? _ecoNovels.where((entry) => 'eco:${entry.key}' == _source).firstOrNull : null;

  String get _sourceLabel {
    if (_source.startsWith('plugin:')) return _plugin?.name ?? 'Plugin';
    if (_source.startsWith('eco:')) return _ecoExtension?.name ?? 'Extension';
    return _builtins[_source]?.label ?? _source;
  }

  bool _enabled(String id) => NovelSourcesService.isEnabled(id, _disabled);

  bool _offered(String id) {
    if (id.startsWith('eco:')) return _ecoNovels.any((entry) => 'eco:${entry.key}' == id);
    if (id.startsWith('plugin:')) return _plugins.any((plugin) => 'plugin:${plugin.url}' == id);
    return _builtins.containsKey(id);
  }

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

  String _fallbackSource() {
    final firstBuiltin = _builtins.keys.where(_enabled).firstOrNull;
    if (firstBuiltin != null) return firstBuiltin;
    final firstPlugin = _plugins.where((plugin) => _enabled('plugin:${plugin.url}')).firstOrNull;
    if (firstPlugin != null) return 'plugin:${firstPlugin.url}';
    final firstEco = _ecoNovels.firstOrNull;
    if (firstEco != null) return 'eco:${firstEco.key}';
    return '';
  }

  Future<void> _loadSources() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final repos = await _service.loadRepositories();
    final plugins = [for (final repo in repos) ...repo.plugins];
    Map<String, BuiltinNovelInfo> builtins = const {};
    try {
      builtins = await NovelBuiltinService.sources();
    } catch (_) {
      builtins = const {};
    }
    List<EcoExtension> ecoNovels = const [];
    try {
      ecoNovels = await EcoService.readingList('novel');
    } catch (_) {
      ecoNovels = const [];
    }
    final disabled = await NovelSourcesService.readDisabled();
    final recent = await _service.recent();
    if (!mounted) return;
    setState(() {
      _repos = repos;
      _plugins = plugins;
      _builtins = builtins;
      _ecoNovels = ecoNovels;
      _disabled = disabled;
      _recent = recent;
    });
    var selected = _source;
    final usable = selected.isNotEmpty &&
        _offered(selected) &&
        (selected.startsWith('eco:') || _enabled(selected));
    if (!usable) {
      selected = _fallbackSource();
      setState(() => _source = selected);
    }
    setState(() {
      _loading = false;
      _books = const [];
      _builtinItems = const [];
      _ecoItems = const [];
      _hasMore = false;
      _page = 1;
    });
    if (selected.isNotEmpty) await _loadBooks(reset: true);
  }

  Future<void> _loadBooks({required bool reset}) async {
    final source = _source;
    if (source.isEmpty) return;
    final token = ++_token;
    final page = reset ? 1 : _page + 1;
    setState(() {
      if (reset) {
        _loading = true;
        _error = null;
        _books = const [];
        _builtinItems = const [];
        _ecoItems = const [];
      } else {
        _loadingMore = true;
      }
    });
    try {
      if (source.startsWith('eco:')) {
        final extension = _ecoExtension;
        if (extension == null) {
          setState(() {
            _loading = false;
            _loadingMore = false;
          });
          return;
        }
        final result = await EcoService.novelSearch(extension, _query, page);
        if (!mounted || token != _token) return;
        final items = result.items;
        setState(() {
          _ecoItems = reset ? items : [..._ecoItems, ...items];
          _books = [
            for (final item in _ecoItems)
              NovelBook(
                path: '${item['url'] ?? ''}',
                name: '${item['title'] ?? 'Novel'}',
                cover: item['cover'] as String?,
              ),
          ];
          _hasMore = result.hasMore;
          _page = page;
          _loading = false;
          _loadingMore = false;
        });
        return;
      }
      if (!source.startsWith('plugin:')) {
        final result = await NovelBuiltinService.search(source, _query, page);
        if (!mounted || token != _token) return;
        setState(() {
          _builtinItems = reset ? result.items : [..._builtinItems, ...result.items];
          _books = [
            for (final novel in _builtinItems)
              NovelBook(path: novel.url, name: novel.title, cover: novel.cover),
          ];
          _hasMore = result.hasMore;
          _page = page;
          _loading = false;
          _loadingMore = false;
        });
        return;
      }
      final plugin = _plugin;
      if (plugin == null) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
        return;
      }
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
        _hasMore = books.length >= 20;
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (reset) {
          _error = error is NovelException ? error.message : '$_sourceLabel could not be reached.';
        }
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

  Future<void> _chooseSource(String id) async {
    if (id == _source || id.isEmpty) return;
    if (!id.startsWith('eco:') && !_enabled(id)) {
      await _toggleSource(id);
      return;
    }
    setState(() => _source = id);
    _query = '';
    _search.clear();
    await _loadBooks(reset: true);
  }

  Future<void> _toggleSource(String id) async {
    final next = await NovelSourcesService.toggle(id);
    if (!mounted) return;
    setState(() => _disabled = next);
    if (!_enabled(_source) && !_source.startsWith('eco:')) {
      final fallback = _fallbackSource();
      setState(() => _source = fallback);
      if (fallback.isNotEmpty) await _loadBooks(reset: true);
    }
  }

  Future<void> _enableAllSources() async {
    await NovelSourcesService.enableAll();
    if (!mounted) return;
    setState(() => _disabled = const []);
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

  List<({String id, String label, String note})> get _sourceOptions {
    final out = <({String id, String label, String note})>[];
    for (final entry in _builtins.entries) {
      if (!_enabled(entry.key)) continue;
      out.add((id: entry.key, label: entry.value.label, note: 'Built-in reader'));
    }
    for (final extension in _ecoNovels) {
      out.add((id: 'eco:${extension.key}', label: extension.name, note: 'Extension'));
    }
    for (final plugin in _plugins) {
      final id = 'plugin:${plugin.url}';
      if (!_enabled(id)) continue;
      out.add((id: id, label: plugin.name, note: 'LNReader plugin'));
    }
    return out;
  }

  Future<void> _pickSource() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => _SourcePickerSheet(options: _sourceOptions, selectedId: _source),
    );
    if (picked == null || !mounted) return;
    await _chooseSource(picked);
  }

  Future<void> _manageSources() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => StatefulBuilder(builder: (sheetContext, setSheet) {
        final colors = sheetContext.praha;
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.68,
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(width: 42, height: 4, decoration: BoxDecoration(color: colors.mutedDim.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(99))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 4),
                  child: Row(
                    children: [
                      Expanded(child: Text('Sources · choose what you read from', style: sheetContext.texts.titleMedium)),
                      GlassIconButton(icon: Icons.close_rounded, size: 34, iconSize: 16, onTap: () => Navigator.of(sheetContext).pop()),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 16),
                    children: [
                      for (final entry in _builtins.entries)
                        _sourceToggle(sheetContext, entry.key, entry.value.label, sheetContext, setSheet),
                      for (final plugin in _plugins)
                        _sourceToggle(sheetContext, 'plugin:${plugin.url}', '${plugin.name} (plugin)', sheetContext, setSheet),
                    ],
                  ),
                ),
                if (_disabled.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: GradientButton(
                      label: 'Turn every source back on',
                      muted: true,
                      expand: true,
                      height: 42,
                      onTap: () async {
                        await _enableAllSources();
                        setSheet(() {});
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _sourceToggle(BuildContext context, String id, String label, BuildContext sheetContext, StateSetter setSheet) {
    final colors = context.praha;
    final checked = _enabled(id);
    return Pressable(
      onTap: () async {
        final next = await NovelSourcesService.toggle(id);
        if (!mounted) return;
        setState(() => _disabled = next);
        setSheet(() {});
        if (!_enabled(_source) && !_source.startsWith('eco:')) {
          final fallback = _fallbackSource();
          if (fallback.isNotEmpty && fallback != _source) {
            setState(() => _source = fallback);
            await _loadBooks(reset: true);
          }
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(checked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 19, color: checked ? colors.accent : colors.mutedDim),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: context.texts.bodyMedium?.copyWith(fontSize: 13.2))),
          ],
        ),
      ),
    );
  }

  Future<void> _openDirectories() async {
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
                      repository: 'lnreader',
                      label: 'LNReader',
                      readers: {
                        'The Wandering Inn': () {
                          Navigator.of(sheetContext).pop();
                          _chooseSource('wanderinginn');
                        },
                      },
                    ),
                    const SizedBox(height: 10),
                    ReadingSourceDirectory(
                      repository: 'ireader',
                      label: 'IReader',
                      readers: {
                        'Standard Ebooks': () {
                          Navigator.of(sheetContext).pop();
                          _chooseSource('standardebooks');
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

  Future<void> _openBook(NovelBook book, {String? initialChapterPath}) async {
    final source = _source;
    if (source.startsWith('eco:')) {
      final extension = _ecoExtension;
      final item = _ecoItems.where((entry) => '${entry['url'] ?? ''}' == book.path).firstOrNull;
      if (extension == null || item == null) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => EcoNovelDetailScreen(extension: extension, novel: item),
      ));
      return;
    }
    if (!source.startsWith('plugin:')) {
      final novel = _builtinItems.where((entry) => entry.url == book.path).firstOrNull;
      if (novel == null) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => BuiltinNovelDetailScreen(novel: novel, sourceLabel: _sourceLabel),
      ));
      return;
    }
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
    setState(() => _source = 'plugin:${plugin.url}');
    _openBook(recent.book, initialChapterPath: recent.chapterPath);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final isPlugin = _source.startsWith('plugin:');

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
                          _source.isEmpty ? 'Built-in readers · LNReader plugins · extensions' : '$_sourceLabel · ${_builtins.length + _plugins.length + _ecoNovels.length} sources',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.tune_rounded, size: 38, iconSize: 18, tooltip: 'Sources', onTap: _manageSources),
                  const SizedBox(width: 6),
                  GlassIconButton(icon: Icons.folder_open_rounded, size: 38, iconSize: 17, tooltip: 'Repositories', onTap: _manageRepositories),
                  const SizedBox(width: 6),
                  GlassIconButton(icon: Icons.add_rounded, size: 38, iconSize: 19, tooltip: 'Add repository', onTap: _addRepository),
                ],
              ),
            ),
            if (_source.isNotEmpty) ...[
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
                            hintText: 'Search $_sourceLabel',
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
                    AuroraChip(label: _sourceLabel, icon: Icons.tune_rounded, selected: true, onTap: _pickSource),
                    const SizedBox(width: 8),
                    if (isPlugin) ...[
                      AuroraChip(label: 'Popular', icon: Icons.local_fire_department_rounded, selected: !_latest, onTap: () => _setMode(latest: false)),
                      const SizedBox(width: 8),
                      AuroraChip(label: 'Latest', icon: Icons.bolt_rounded, selected: _latest, onTap: () => _setMode(latest: true)),
                      const SizedBox(width: 8),
                    ],
                    AuroraChip(label: 'Directories', icon: Icons.explore_rounded, selected: false, onTap: _openDirectories),
                  ],
                ),
              ),
            ],
            Expanded(child: _buildBody(colors, _hasMore)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PrahaColors colors, bool hasMore) {
    if (_loading && _books.isEmpty) {
      return const Padding(padding: EdgeInsets.only(top: 10), child: SkeletonGrid(count: 9));
    }
    if (_builtins.isEmpty && _plugins.isEmpty && _ecoNovels.isEmpty) {
      return EmptyState(
        icon: Icons.menu_book_rounded,
        title: 'No novel sources yet',
        message: 'Add an LNReader-compatible repository (its plugins.json) or switch a source back on in Sources.',
        action: GradientButton(label: 'Add repository', icon: Icons.add_rounded, onTap: _addRepository),
      );
    }
    if (_error != null && _books.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: '$_sourceLabel couldn’t load',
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
              message: _query.isEmpty ? 'Try another source or search a title.' : 'Try a shorter title or another source.',
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
            gridDelegate: _posterGrid,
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
              onTap: _loadingMore ? null : () => _loadBooks(reset: false),
            ),
          ),
      ],
    );
  }
}

class _SourcePickerSheet extends StatefulWidget {
  const _SourcePickerSheet({required this.options, required this.selectedId});

  final List<({String id, String label, String note})> options;
  final String selectedId;

  @override
  State<_SourcePickerSheet> createState() => _SourcePickerSheetState();
}

class _SourcePickerSheetState extends State<_SourcePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final options = widget.options
        .where((option) => _query.isEmpty || option.label.toLowerCase().contains(_query.toLowerCase()))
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
                  hintText: 'Filter sources',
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
                  for (final option in options)
                    Pressable(
                      onTap: () => Navigator.of(context).pop(option.id),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: option.id == widget.selectedId ? colors.accent.withValues(alpha: 0.14) : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    option.label,
                                    style: context.texts.titleSmall?.copyWith(
                                      fontSize: 13,
                                      color: option.id == widget.selectedId ? colors.accent : colors.text,
                                    ),
                                  ),
                                  Text(option.note, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.2)),
                                ],
                              ),
                            ),
                            if (option.id == widget.selectedId) Icon(Icons.check_circle_rounded, color: colors.accent, size: 18),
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
