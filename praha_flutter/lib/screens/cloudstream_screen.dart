import 'package:material_ui/material_ui.dart';

import '../services/cloudstream_service.dart';
import '../services/native_bridge.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';
import 'player_screen.dart';

/// CloudStream — repositories, installed `.cs3` extensions and a search across
/// every installed provider, backed by the native host (the extension bytecode
/// runs on Android through the bridge).
class CloudStreamScreen extends StatefulWidget {
  const CloudStreamScreen({super.key});

  @override
  State<CloudStreamScreen> createState() => _CloudStreamScreenState();
}

class _CloudStreamScreenState extends State<CloudStreamScreen> {
  final TextEditingController _search = TextEditingController();
  List<Map<String, dynamic>> _repos = const [];
  List<Map<String, dynamic>> _installed = const [];
  List<Map<String, dynamic>> _batches = const [];
  bool _loading = true;
  bool _searching = false;
  bool _searched = false;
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
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repos = await CloudStreamService.repositories();
      final installed = await CloudStreamService.installedPlugins();
      if (!mounted) return;
      setState(() {
        _repos = repos;
        _installed = installed;
        _loading = false;
      });
    } on NativeBridgeException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'CloudStream could not be reached.';
      });
    }
  }

  Future<void> _addRepository([String? preset]) async {
    final controller = TextEditingController(text: preset ?? '');
    final url = await showDialog<String>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return AlertDialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Add CloudStream repository', style: context.texts.titleLarge?.copyWith(fontSize: 19)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paste a repository URL (repo.json) — short codes like “!abc” work too, as in the official app.',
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
                  hintText: 'https://…/repo.json',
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
    await _run(() async {
      await CloudStreamService.addRepository(url);
      await _load();
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _error = null);
    try {
      await action();
    } on NativeBridgeException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _searchNow() async {
    final query = _search.text.trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _searched = true;
      _batches = const [];
      _error = null;
    });
    try {
      final batches = await CloudStreamService.search(query);
      if (!mounted) return;
      setState(() {
        _batches = batches;
        _searching = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = error is NativeBridgeException ? error.message : 'The extensions could not search right now.';
      });
    }
  }

  Future<void> _browseRepository(Map<String, dynamic> repo) async {
    final url = '${repo['url'] ?? ''}';
    final name = '${repo['name'] ?? 'Repository'}';
    List<Map<String, dynamic>> plugins;
    try {
      plugins = await CloudStreamService.repoPlugins(url);
    } catch (error) {
      if (mounted) setState(() => _error = error is NativeBridgeException ? error.message : 'Could not read $name.');
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => _RepoPluginsSheet(
        repositoryUrl: url,
        repositoryName: name,
        plugins: plugins,
        onChanged: _load,
      ),
    );
  }

  Future<void> _updateAll() async {
    await _run(() async {
      final updated = await CloudStreamService.updatePlugins();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(updated.isEmpty ? 'Everything is up to date.' : 'Updated ${updated.length} extension${updated.length == 1 ? '' : 's'}.')),
        );
      }
    });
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
                        Text('CloudStream', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          'Extensions for movies, series and anime · native host',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.add_rounded, size: 40, iconSize: 20, tooltip: 'Add repository', onTap: () => _addRepository()),
                ],
              ),
            ),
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
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _searchNow(),
                        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Search every provider',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                      ),
                    ),
                    if (_searching)
                      const Padding(
                        padding: EdgeInsets.only(right: 12),
                        child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    else
                      GlassIconButton(icon: Icons.arrow_forward_rounded, size: 34, iconSize: 16, tooltip: 'Search', onTap: _searchNow),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
                child: GlassCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded, color: colors.danger, size: 18),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger))),
                    ],
                  ),
                ),
              ),
            Expanded(child: _buildBody(colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PrahaColors colors) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(children: [ShimmerBox(height: 96, radius: 20), SizedBox(height: 10), ShimmerBox(height: 96, radius: 20)]),
      );
    }
    if (_searched && _search.text.trim().isNotEmpty) {
      final hasItems = _batches.any((batch) => batch['items'] is List && (batch['items'] as List).isNotEmpty);
      if (_searching && _batches.isEmpty) {
        return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
      }
      if (!hasItems) {
        return EmptyState(
          icon: Icons.search_off_rounded,
          title: 'No results',
          message: _installed.isEmpty
              ? 'Install a CloudStream extension first, then search again.'
              : 'No provider listed anything for “${_search.text.trim()}”.',
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 40),
        children: [
          for (final batch in _batches)
            if (batch['items'] is List && (batch['items'] as List).isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8, top: 4),
                child: Text('${batch['apiName']}', style: context.texts.titleMedium?.copyWith(fontSize: 14)),
              ),
              for (final item in batch['items'] as List)
                if (item is Map)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _SearchTile(
                      item: Map<String, dynamic>.from(item),
                      apiName: '${batch['apiName']}',
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => CloudStreamDetailScreen(apiName: '${batch['apiName']}', item: Map<String, dynamic>.from(item)),
                      )),
                    ),
                  ),
            ],
        ],
      );
    }
    if (_repos.isEmpty && _installed.isEmpty) {
      return EmptyState(
        icon: Icons.extension_rounded,
        title: 'No extensions yet',
        message: 'Add a CloudStream repository, install a provider (.cs3), and its catalogues become searchable here.',
        action: GradientButton(label: 'Add repository', icon: Icons.add_rounded, onTap: () => _addRepository()),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 40),
      children: [
        if (_installed.isNotEmpty) ...[
          Row(
            children: [
              Expanded(child: Text('Installed', style: context.texts.titleLarge?.copyWith(fontSize: 18))),
              TextButton(
                onPressed: _updateAll,
                child: Text('Update all', style: context.texts.labelMedium?.copyWith(color: colors.accent)),
              ),
            ],
          ),
          for (final plugin in _installed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GlassCard(
                padding: const EdgeInsets.all(12),
                radius: 18,
                child: Row(
                  children: [
                    Icon(Icons.extension_rounded, size: 20, color: colors.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${plugin['name'] ?? plugin['internalName']}', style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                          Text(
                            [
                              'v${plugin['version'] ?? '?'}',
                              '${plugin['providerCount'] ?? 0} provider${plugin['providerCount'] == 1 ? '' : 's'}',
                              if (plugin['error'] != null && '${plugin['error']}'.isNotEmpty) '${plugin['error']}',
                              if (plugin['loaded'] != true) 'not loaded',
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.4),
                          ),
                        ],
                      ),
                    ),
                    GlassIconButton(
                      icon: Icons.delete_outline_rounded,
                      size: 34,
                      iconSize: 16,
                      tooltip: 'Uninstall',
                      onTap: () => _run(() async {
                        await CloudStreamService.uninstallPlugin('${plugin['internalName']}');
                        await _load();
                      }),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 14),
        ],
        if (_repos.isNotEmpty) ...[
          Text('Repositories', style: context.texts.titleLarge?.copyWith(fontSize: 18)),
          const SizedBox(height: 8),
          for (final repo in _repos)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${repo['name'] ?? 'Repository'}', style: context.texts.titleMedium?.copyWith(fontSize: 14.5)),
                              if ((repo['description'] ?? '').toString().isNotEmpty)
                                Text(
                                  '${repo['description']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5),
                                ),
                            ],
                          ),
                        ),
                        GlassIconButton(
                          icon: Icons.delete_outline_rounded,
                          size: 34,
                          iconSize: 16,
                          tooltip: 'Remove',
                          onTap: () => _run(() async {
                            await CloudStreamService.removeRepository('${repo['url']}');
                            await _load();
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        Pressable(
                          onTap: () => _browseRepository(repo),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: colors.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: colors.accent.withValues(alpha: 0.35)),
                            ),
                            child: Text('Browse extensions', style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 11)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _SearchTile extends StatelessWidget {
  const _SearchTile({required this.item, required this.apiName, required this.onTap});
  final Map<String, dynamic> item;
  final String apiName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GlassCard(
      padding: const EdgeInsets.all(10),
      radius: 18,
      onTap: onTap,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 46,
              height: 66,
              child: RemoteImage(url: '${item['posterUrl'] ?? ''}', fallbackIcon: Icons.movie_creation_outlined),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${item['name'] ?? 'Untitled'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                const SizedBox(height: 3),
                Text(
                  [apiName, if (item['quality'] != null) '${item['quality']}'.toLowerCase()].join(' · '),
                  style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.4),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
        ],
      ),
    );
  }
}

class _RepoPluginsSheet extends StatefulWidget {
  const _RepoPluginsSheet({
    required this.repositoryUrl,
    required this.repositoryName,
    required this.plugins,
    required this.onChanged,
  });

  final String repositoryUrl;
  final String repositoryName;
  final List<Map<String, dynamic>> plugins;
  final Future<void> Function() onChanged;

  @override
  State<_RepoPluginsSheet> createState() => _RepoPluginsSheetState();
}

class _RepoPluginsSheetState extends State<_RepoPluginsSheet> {
  String? _busy;

  Future<void> _install(Map<String, dynamic> plugin) async {
    final internalName = '${plugin['internalName']}';
    setState(() => _busy = internalName);
    try {
      await CloudStreamService.installPlugin(widget.repositoryUrl, internalName);
      await widget.onChanged();
      if (mounted) {
        setState(() {
          plugin['installed'] = true;
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error is NativeBridgeException ? error.message : 'The extension could not be installed.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.82,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 42, height: 4, decoration: BoxDecoration(color: colors.mutedDim.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(99))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.repositoryName, style: context.texts.titleLarge),
                        Text('${widget.plugins.length} extensions', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.close_rounded, size: 34, iconSize: 16, onTap: () => Navigator.of(context).pop()),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                itemCount: widget.plugins.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final plugin = widget.plugins[index];
                  final name = '${plugin['name'] ?? plugin['internalName']}';
                  final installed = plugin['installed'] == true;
                  final update = plugin['updateAvailable'] == true;
                  final busy = _busy == '${plugin['internalName']}';
                  return GlassCard(
                    padding: const EdgeInsets.all(12),
                    radius: 16,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  'v${plugin['version'] ?? '?'}',
                                  if (plugin['language'] != null) '${plugin['language']}',
                                  if (plugin['status'] != null && '${plugin['status']}' != '1') 'status ${plugin['status']}',
                                ].join(' · '),
                                style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.3),
                              ),
                              if ((plugin['description'] ?? '').toString().isNotEmpty)
                                Text(
                                  '${plugin['description']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        busy
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : Pressable(
                                onTap: installed && !update ? null : () => _install(plugin),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: installed && !update
                                        ? colors.surfaceHigh.withValues(alpha: 0.7)
                                        : colors.accent.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(color: installed && !update ? colors.line : colors.accent.withValues(alpha: 0.4)),
                                  ),
                                  child: Text(
                                    installed && !update ? 'Installed' : update ? 'Update' : installed ? 'Reinstall' : 'Install',
                                    style: context.texts.labelSmall?.copyWith(
                                      color: installed && !update ? colors.muted : colors.accent,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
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
    );
  }
}

/// One CloudStream title: its details and playable episodes from the provider.
class CloudStreamDetailScreen extends StatefulWidget {
  const CloudStreamDetailScreen({super.key, required this.apiName, required this.item});

  final String apiName;
  final Map<String, dynamic> item;

  @override
  State<CloudStreamDetailScreen> createState() => _CloudStreamDetailScreenState();
}

class _CloudStreamDetailScreenState extends State<CloudStreamDetailScreen> {
  Map<String, dynamic>? _load;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fetch();
    });
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final url = '${widget.item['url'] ?? ''}';
      final load = await CloudStreamService.loadTitle(widget.apiName, url);
      if (!mounted) return;
      setState(() {
        _load = load;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is NativeBridgeException ? error.message : 'This title could not be loaded.';
      });
    }
  }

  Future<void> _play(Map<String, dynamic> playable) async {
    final data = '${playable['data'] ?? ''}';
    final label = '${playable['label'] ?? 'Episode'}';
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Center(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: context.praha.surfaceHigh, borderRadius: BorderRadius.circular(20)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(strokeWidth: 2.4),
              const SizedBox(height: 12),
              Text('Finding sources…', style: context.texts.bodySmall),
            ],
          ),
        ),
      ),
    );
    try {
      final links = await CloudStreamService.getLinks(widget.apiName, data);
      if (!mounted) return;
      Navigator.of(context).maybePop();
      final sources = CloudStreamService.toStreamResults(widget.apiName, links);
      if (sources.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This episode listed no playable sources.')));
        return;
      }
      final queue = [
        for (final source in sources)
          PlaybackSource(
            url: source.url!,
            mediaTitle: '${_load?['name'] ?? widget.item['name'] ?? ''}',
            subtitle: [label, source.displayTitle].where((part) => part.isNotEmpty).join(' · '),
            sourceName: source.addonName,
            headers: source.headers,
          ),
      ];
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlayerScreen(queue: queue)));
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context).maybePop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is NativeBridgeException ? error.message : 'Sources could not be loaded.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final load = _load;
    final title = '${load?['name'] ?? widget.item['name'] ?? 'Title'}';
    final playables = (load?['playables'] is List) ? load!['playables'] as List : const [];
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset > 0 ? 8 : 14, PrahaSpace.pageH, 8),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge)),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _error != null
                      ? EmptyState(
                          icon: Icons.cloud_off_rounded,
                          title: 'Couldn’t load',
                          message: _error!,
                          action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _fetch),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 40),
                          children: [
                            GlassCard(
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
                                      child: RemoteImage(
                                        url: '${load?['posterUrl'] ?? widget.item['posterUrl'] ?? ''}',
                                        fallbackIcon: Icons.movie_creation_outlined,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 17)),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            MetaTag(label: widget.apiName),
                                            if (load?['year'] != null) MetaTag(label: '${load!['year']}'),
                                            if ((load?['kind'] ?? '') != '') MetaTag(label: '${load!['kind']}'),
                                            if (load?['score'] != null) MetaTag(label: '★ ${load!['score']}'),
                                          ],
                                        ),
                                        if ((load?['plot'] ?? '').toString().isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          Text(
                                            '${load!['plot']}',
                                            maxLines: 4,
                                            overflow: TextOverflow.ellipsis,
                                            style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5, height: 1.4),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              playables.length == 1 ? 'Play' : 'Episodes',
                              style: context.texts.titleLarge?.copyWith(fontSize: 18),
                            ),
                            const SizedBox(height: 8),
                            if (playables.isEmpty)
                              Text('This provider listed nothing playable.', style: context.texts.bodySmall?.copyWith(color: colors.muted))
                            else
                              for (final playable in playables)
                                if (playable is Map)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: GlassCard(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                      radius: 16,
                                      onTap: () => _play(Map<String, dynamic>.from(playable)),
                                      child: Row(
                                        children: [
                                          Icon(Icons.play_circle_outline_rounded, size: 18, color: colors.accent),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              '${playable['label'] ?? playable['name'] ?? 'Play'}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: context.texts.titleSmall?.copyWith(fontSize: 13),
                                            ),
                                          ),
                                          Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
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
