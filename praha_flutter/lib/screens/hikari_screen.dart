import 'package:material_ui/material_ui.dart';

import '../services/hikari_service.dart';
import '../services/network_tools_service.dart';
import '../services/native_bridge.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';
import 'player_screen.dart';

/// Hikari extensions — install `.hiki` packages from a repository, enable or
/// disable them, and browse their providers, catalogs and titles through the
/// native host.
class HikariScreen extends StatefulWidget {
  const HikariScreen({super.key});

  @override
  State<HikariScreen> createState() => _HikariScreenState();
}

class _HikariScreenState extends State<HikariScreen> {
  List<Map<String, dynamic>> _installed = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final installed = await HikariService.installed();
      if (!mounted) return;
      setState(() {
        _installed = installed;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is NativeBridgeException ? error.message : 'Hikari extensions could not be read.';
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
          title: Text('Add Hikari repository', style: context.texts.titleLarge?.copyWith(fontSize: 19)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paste a Hikari repository URL, or a github.com/owner/repo address — its builds branch repo.json is fetched.',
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
                  hintText: 'github.com/owner/repo',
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
            TextButton(onPressed: () => Navigator.of(context).pop(controller.text.trim()), child: Text('Load', style: context.texts.labelLarge?.copyWith(color: colors.accent))),
          ],
        );
      },
    );
    controller.dispose();
    if (url == null || url.isEmpty || !mounted) return;
    setState(() => _error = null);
    try {
      final repo = await HikariService.loadRepo(url);
      if (!mounted) return;
      final plugins = (repo['plugins'] is List) ? repo['plugins'] as List : const [];
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: context.praha.bgSoft,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (sheetContext) => _HikariRepoSheet(
          repoName: '${repo['name'] ?? 'Hikari repository'}',
          plugins: plugins.whereType<Map>().map((entry) => Map<String, dynamic>.from(entry)).toList(),
          onInstalled: _load,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error is NativeBridgeException ? error.message : 'That repository could not be loaded.');
    }
  }

  Future<void> _openExtension(Map<String, dynamic> entry) async {
    final id = '${entry['id'] ?? ''}';
    List<Map<String, dynamic>> providers;
    try {
      providers = await HikariService.providers(id);
    } catch (error) {
      if (mounted) setState(() => _error = error is NativeBridgeException ? error.message : 'This extension could not list its providers.');
      return;
    }
    if (!mounted) return;
    if (providers.isEmpty) {
      setState(() => _error = 'This extension has no enabled provider.');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 18),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
              child: Text('Providers', style: context.texts.titleLarge),
            ),
            for (final provider in providers)
              Pressable(
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => HikariBrowseScreen(provider: provider),
                  ));
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${provider['name'] ?? 'Provider'}', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                            if ((provider['description'] ?? '').toString().isNotEmpty)
                              Text(
                                '${provider['description']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.texts.labelSmall?.copyWith(color: context.praha.mutedDim, fontSize: 10.5),
                              ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: context.praha.mutedDim),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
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
                        Text('Hikari extensions', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          '.hiki packages · native providers and streams',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.add_rounded, size: 40, iconSize: 20, tooltip: 'Add repository', onTap: () => _addRepository()),
                ],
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
            Expanded(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Column(children: [ShimmerBox(height: 96, radius: 20), SizedBox(height: 10), ShimmerBox(height: 96, radius: 20)]),
                    )
                  : _installed.isEmpty
                      ? EmptyState(
                          icon: Icons.travel_explore_rounded,
                          title: 'No Hikari extensions yet',
                          message: 'Add a Hikari repository to install .hiki packages. The official repository is offered first.',
                          action: GradientButton(
                            label: 'Add repository',
                            icon: Icons.add_rounded,
                            onTap: () => _addRepository(HikariService.defaultRepo),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 40),
                          itemCount: _installed.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final entry = _installed[index];
                            final enabled = entry['enabled'] != false;
                            final providers = (entry['providers'] is List) ? entry['providers'] as List : const [];
                            return GlassCard(
                              padding: const EdgeInsets.all(14),
                              radius: 20,
                              onTap: enabled ? () => _openExtension(entry) : null,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('${entry['name'] ?? 'Extension'}', style: context.texts.titleMedium?.copyWith(fontSize: 14.5)),
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            if ((entry['version'] ?? '').toString().isNotEmpty) 'v${entry['version']}',
                                            '${providers.length} provider${providers.length == 1 ? '' : 's'}',
                                            if (entry['adult'] == true) '18+',
                                          ].join(' · '),
                                          style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Switch(
                                    value: enabled,
                                    onChanged: (value) async {
                                      try {
                                        await HikariService.setEnabled('${entry['id']}', value);
                                        await _load();
                                      } catch (_) {
                                        // Leave the switch as it was on a failed save.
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
    );
  }
}

class _HikariRepoSheet extends StatefulWidget {
  const _HikariRepoSheet({required this.repoName, required this.plugins, required this.onInstalled});
  final String repoName;
  final List<Map<String, dynamic>> plugins;
  final Future<void> Function() onInstalled;

  @override
  State<_HikariRepoSheet> createState() => _HikariRepoSheetState();
}

class _HikariRepoSheetState extends State<_HikariRepoSheet> {
  String? _busy;

  Future<void> _install(Map<String, dynamic> entry) async {
    setState(() => _busy = '${entry['url']}');
    try {
      await HikariService.install(entry);
      await widget.onInstalled();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Installed ${entry['name']}')));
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
                        Text(widget.repoName, style: context.texts.titleLarge),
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
                  final busy = _busy == '${plugin['url']}';
                  return GlassCard(
                    padding: const EdgeInsets.all(12),
                    radius: 16,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${plugin['name'] ?? 'Extension'}', style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                              if ((plugin['description'] ?? '').toString().isNotEmpty)
                                Text(
                                  '${plugin['description']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11),
                                ),
                              Text(
                                [if ((plugin['version'] ?? '').toString().isNotEmpty) 'v${plugin['version']}', if (plugin['adult'] == true) '18+'].join(' · '),
                                style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.2),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        busy
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : Pressable(
                                onTap: () => _install(plugin),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: colors.accent.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(color: colors.accent.withValues(alpha: 0.4)),
                                  ),
                                  child: Text('Install', style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 11)),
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

/// A Hikari provider's catalogs and search results.
class HikariBrowseScreen extends StatefulWidget {
  const HikariBrowseScreen({super.key, required this.provider});
  final Map<String, dynamic> provider;

  @override
  State<HikariBrowseScreen> createState() => _HikariBrowseScreenState();
}

class _HikariBrowseScreenState extends State<HikariBrowseScreen> {
  final TextEditingController _search = TextEditingController();
  List<Map<String, dynamic>> _catalogs = const [];
  List<Map<String, dynamic>> _items = const [];
  String? _catalogId;
  bool _loading = true;
  bool _searching = false;
  String? _error;

  String get _key => '${widget.provider['key']}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCatalogs();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadCatalogs() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final catalogs = await HikariService.catalogs(_key);
      if (!mounted) return;
      setState(() {
        _catalogs = catalogs;
        _catalogId = catalogs.isEmpty ? null : '${catalogs.first['id']}';
        _loading = false;
      });
      if (catalogs.isNotEmpty) await _browse(_catalogId!);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is NativeBridgeException ? error.message : 'This provider could not list its catalogs.';
      });
    }
  }

  Future<void> _browse(String catalogId) async {
    setState(() {
      _catalogId = catalogId;
      _searching = true;
      _error = null;
      _items = const [];
    });
    try {
      final items = await HikariService.browse(_key, catalogId, '');
      if (!mounted) return;
      setState(() {
        _items = items;
        _searching = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = error is NativeBridgeException ? error.message : 'This catalog could not be loaded.';
      });
    }
  }

  Future<void> _searchNow() async {
    final query = _search.text.trim();
    if (query.isEmpty) {
      if (_catalogId != null) await _browse(_catalogId!);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _error = null;
      _items = const [];
    });
    try {
      final items = await HikariService.browse(_key, _catalogId ?? '', query);
      if (!mounted) return;
      setState(() {
        _items = items;
        _searching = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = error is NativeBridgeException ? error.message : 'Search failed.';
      });
    }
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
                        Text('${widget.provider['name'] ?? 'Provider'}', style: context.texts.headlineMedium?.copyWith(fontSize: 22)),
                        Text(
                          'Hikari provider',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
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
                          hintText: 'Search this provider',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GlassIconButton(icon: Icons.arrow_forward_rounded, size: 34, iconSize: 16, tooltip: 'Search', onTap: _searchNow),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
            if (_catalogs.isNotEmpty)
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                  children: [
                    for (final catalog in _catalogs) ...[
                      AuroraChip(
                        label: '${catalog['name'] ?? catalog['id']}',
                        selected: _catalogId == '${catalog['id']}' && _search.text.trim().isEmpty,
                        onTap: () {
                          _search.clear();
                          _browse('${catalog['id']}');
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                child: Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
              ),
            Expanded(
              child: _loading || (_searching && _items.isEmpty)
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _items.isEmpty
                      ? const EmptyState(
                          icon: Icons.search_off_rounded,
                          title: 'Nothing here',
                          message: 'Try a search or another catalog.',
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 40),
                          gridDelegate: posterGridDelegate,
                          itemCount: _items.length,
                          itemBuilder: (context, index) {
                            final media = _items[index];
                            return Pressable(
                              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => HikariDetailScreen(provider: widget.provider, media: media),
                              )),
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
                                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 18, offset: const Offset(0, 8))],
                                      ),
                                      child: RemoteImage(
                                        url: '${media['posterUrl'] ?? ''}',
                                        radius: BorderRadius.circular(17),
                                        fallbackIcon: Icons.movie_creation_outlined,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${media['title'] ?? 'Untitled'}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.texts.titleSmall?.copyWith(fontSize: 12.4, height: 1.25),
                                  ),
                                  if (media['year'] != null)
                                    Text('${media['year']}', style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.3)),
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

/// One Hikari title: its details, episodes and streams.
class HikariDetailScreen extends StatefulWidget {
  const HikariDetailScreen({super.key, required this.provider, required this.media});
  final Map<String, dynamic> provider;
  final Map<String, dynamic> media;

  @override
  State<HikariDetailScreen> createState() => _HikariDetailScreenState();
}

class _HikariDetailScreenState extends State<HikariDetailScreen> {
  Map<String, dynamic>? _details;
  bool _loading = true;
  String? _error;
  String? _busyLabel;

  String get _key => '${widget.provider['key']}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final details = await HikariService.details(_key, widget.media);
      if (!mounted) return;
      setState(() {
        _details = details;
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

  Future<void> _play(Map<String, dynamic>? episode, String label) async {
    setState(() => _busyLabel = label);
    try {
      final rows = await HikariService.rawStreams(_key, widget.media, episode);
      if (!mounted) return;
      final streams = HikariService.toStreams('${widget.provider['name'] ?? 'Hikari'}', rows);
      if (streams.isEmpty) {
        setState(() => _busyLabel = null);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No streams were listed for that episode.')));
        return;
      }
      final httpStreams = streams.where((stream) => stream.url != null && stream.url!.startsWith('http')).toList();
      if (httpStreams.isEmpty) {
        setState(() => _busyLabel = null);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('These streams are torrents or YouTube links only.')));
        return;
      }
      setState(() => _busyLabel = null);
      final mediaTitle = '${_details?['media'] is Map ? (_details!['media'] as Map)['title'] ?? widget.media['title'] : widget.media['title']}';
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          queue: [
            for (final stream in httpStreams)
              PlaybackSource(
                url: stream.url!,
                mediaTitle: mediaTitle,
                subtitle: [label, stream.displayTitle].where((part) => part.isNotEmpty).join(' · '),
                sourceName: stream.addonName,
                headers: stream.headers,
              ),
          ],
        ),
      ));
    } catch (error) {
      if (!mounted) return;
      setState(() => _busyLabel = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is NativeBridgeException ? error.message : 'The streams could not be loaded.')),
      );
    }
  }

  Future<void> _download(Map<String, dynamic>? episode, String label) async {
    if (_busyLabel != null) return;
    setState(() => _busyLabel = 'download:$label');
    try {
      final rows = await HikariService.rawStreams(_key, widget.media, episode);
      if (!mounted) return;
      final streams = HikariService.toStreams('${widget.provider['name'] ?? 'Hikari'}', rows);
      final httpStreams = streams.where((stream) => stream.url != null && stream.url!.startsWith('http')).toList();
      if (httpStreams.isEmpty) {
        setState(() => _busyLabel = null);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No downloadable stream was listed for that episode.')));
        return;
      }
      final mediaTitle = '${_details?['media'] is Map ? (_details!['media'] as Map)['title'] ?? widget.media['title'] : widget.media['title']}';
      final title = '$mediaTitle $label'.trim().replaceAll(RegExp(r'\s+'), ' ');
      final stream = httpStreams.first;
      final isHls = RegExp(r'\.m3u8', caseSensitive: false).hasMatch(Uri.parse(stream.url!).path) ||
          (stream.format ?? '').toLowerCase() == 'hls';
      final id = await NetworkToolsService.queueDownload({
        'url': stream.url,
        'title': title,
        'headers': stream.headers,
        'hls': isHls,
        'height': 0,
        'export': false,
      });
      if (!mounted) return;
      setState(() => _busyLabel = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(id.isEmpty ? 'That stream could not be queued for download.' : 'Background download queued — run on the native engine.'),
      ));
    } catch (error) {
      if (!mounted) return;
      setState(() => _busyLabel = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is NativeBridgeException ? error.message : 'The download could not be queued.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final media = (_details?['media'] is Map) ? Map<String, dynamic>.from(_details!['media'] as Map) : widget.media;
    final episodes = (_details?['episodes'] is List)
        ? (_details!['episodes'] as List).whereType<Map>().map((entry) => Map<String, dynamic>.from(entry)).toList()
        : const <Map<String, dynamic>>[];
    final title = '${media['title'] ?? widget.media['title'] ?? 'Title'}';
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
                          action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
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
                                      child: RemoteImage(url: '${media['posterUrl'] ?? ''}', fallbackIcon: Icons.movie_creation_outlined),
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
                                            MetaTag(label: '${widget.provider['name'] ?? 'Hikari'}'),
                                            if (media['year'] != null) MetaTag(label: '${media['year']}'),
                                            if (media['type'] != null) MetaTag(label: '${media['type']}'.toLowerCase()),
                                          ],
                                        ),
                                        if ((media['overview'] ?? '').toString().isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          Text(
                                            '${media['overview']}',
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
                            Text(episodes.isEmpty ? 'Play' : 'Episodes', style: context.texts.titleLarge?.copyWith(fontSize: 18)),
                            const SizedBox(height: 8),
                            if (episodes.isEmpty)
                              GlassCard(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                radius: 16,
                                onTap: _busyLabel == null ? () => _play(null, 'Movie') : null,
                                child: Row(
                                  children: [
                                    Icon(Icons.play_circle_outline_rounded, size: 18, color: colors.accent),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text(_busyLabel ?? 'Play', style: context.texts.titleSmall?.copyWith(fontSize: 13))),
                                    IconButton(
                                      icon: Icon(Icons.download_rounded, size: 18, color: colors.muted),
                                      tooltip: 'Download',
                                      onPressed: _busyLabel == null ? () => _download(null, 'Movie') : null,
                                    ),
                                    Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
                                  ],
                                ),
                              )
                            else
                              for (final episode in episodes)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: GlassCard(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                    radius: 16,
                                    onTap: _busyLabel == null
                                        ? () => _play(episode, 'S${episode['season'] ?? 1} · E${episode['number'] ?? '?'}')
                                        : null,
                                    child: Row(
                                      children: [
                                        Icon(Icons.play_circle_outline_rounded, size: 18, color: colors.accent),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'S${episode['season'] ?? 1} E${episode['number'] ?? '?'} · ${episode['name'] ?? 'Episode'}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: context.texts.titleSmall?.copyWith(fontSize: 12.5),
                                          ),
                                        ),
                                        if (_busyLabel == 'S${episode['season'] ?? 1} · E${episode['number'] ?? '?'}')
                                          const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                        else ...[
                                          IconButton(
                                            icon: Icon(Icons.download_rounded, size: 17, color: colors.muted),
                                            tooltip: 'Download',
                                            onPressed: _busyLabel == null
                                                ? () => _download(episode, 'S${episode['season'] ?? 1}E${episode['number'] ?? '?'}')
                                                : null,
                                          ),
                                          Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
                                        ],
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
