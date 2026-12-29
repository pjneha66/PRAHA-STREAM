import 'package:material_ui/material_ui.dart';

import '../services/eco_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';

/// Extension ecosystems: Sora, SkyStream, Zangetsu and AnymeX repositories.
/// Each install is validated in the sandbox before it is stored, and only
/// reaches public addresses.
class EcosystemsScreen extends StatefulWidget {
  const EcosystemsScreen({super.key});

  @override
  State<EcosystemsScreen> createState() => _EcosystemsScreenState();
}

class _EcosystemsScreenState extends State<EcosystemsScreen> {
  final TextEditingController _repoUrl = TextEditingController();
  Map<String, List<EcoRepoInfo>> _defaults = const {};
  List<EcoExtension> _installed = const [];
  String? _activeRepoName;
  List<EcoListing> _listings = const [];
  bool _loadingList = false;
  bool _loading = true;
  String? _listError;
  String? _busyKey;
  final Map<String, String> _installedKeys = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _repoUrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final defaults = await EcoService.defaults();
      final installed = await EcoService.list();
      if (!mounted) return;
      setState(() {
        _defaults = defaults;
        _installed = installed;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    final installed = await EcoService.list();
    if (!mounted) return;
    setState(() => _installed = installed);
  }

  Future<void> _loadRepo(EcoRepoInfo repo) async {
    if (_loadingList) return;
    setState(() {
      _loadingList = true;
      _listError = null;
      _activeRepoName = repo.name;
      _listings = const [];
      _installedKeys.clear();
    });
    try {
      final loaded = await EcoService.loadRepo(repo.url);
      if (!mounted) return;
      setState(() {
        _listings = loaded.listings;
        for (final entry in loaded.listings) {
          _installedKeys[entry.key] = loaded.ecosystem;
        }
        _loadingList = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingList = false;
        _listError = _clean(error);
      });
    }
  }

  String _clean(Object error) =>
      error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');

  bool _isInstalled(EcoListing listing) => _installed.any((entry) =>
      entry.key == listing.key || (entry.ecosystem == 'sora' && 'sora-manifest:${entry.raw['sourceUrl']}' == listing.key));

  Future<void> _install(EcoListing listing) async {
    if (_busyKey != null) return;
    final ecosystem = _installedKeys[listing.key] ?? _ecosystemOfKey(listing.key);
    setState(() {
      _busyKey = listing.key;
      _listError = null;
    });
    try {
      final result = await EcoService.install(ecosystem, _activeRepoUrl ?? '', listing.entry);
      if (!mounted) return;
      setState(() => _busyKey = null);
      await _refresh();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.showSnackBar(SnackBar(content: Text(result.ok ? '${listing.name} installed.' : (result.error ?? 'The install failed.'))));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busyKey = null;
        _listError = _clean(error);
      });
    }
  }

  String? _activeRepoUrl;

  String _ecosystemOfKey(String key) {
    if (key.startsWith('skystream:')) return 'skystream';
    if (key.startsWith('zangetsu:')) return 'zangetsu';
    if (key.startsWith('anymex')) return 'anymex';
    return 'sora';
  }

  Future<void> _openSettings(EcoExtension extension) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EcoSettingsSheet(extension: extension),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    const labels = {'sora': 'Sora', 'skystream': 'SkyStream', 'zangetsu': 'Zangetsu', 'anymex': 'AnymeX'};
    final grouped = <String, List<EcoExtension>>{'sora': [], 'skystream': [], 'zangetsu': [], 'anymex': []};
    for (final entry in _installed) {
      grouped[entry.ecosystem]?.add(entry);
    }
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset > 0 ? 8 : 14, PrahaSpace.pageH, 40),
          children: [
            Row(
              children: [
                GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Extension ecosystems', style: context.texts.headlineMedium?.copyWith(fontSize: 23)),
                      Text(
                        'Sora, SkyStream, Zangetsu and AnymeX repositories. Each install is validated in the sandbox before it is stored.',
                        style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
              )
            else
              for (final ecosystem in const ['sora', 'skystream', 'zangetsu', 'anymex'])
                for (final repo in _defaults[ecosystem] ?? const <EcoRepoInfo>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: GlassCard(
                      padding: const EdgeInsets.all(13),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              MetaTag(label: labels[ecosystem] ?? ecosystem),
                              const Spacer(),
                              if (_activeRepoName == repo.name && _loadingList)
                                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(repo.name, style: context.texts.titleSmall?.copyWith(fontSize: 13.4)),
                          if (repo.description.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(repo.description, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.2)),
                          ],
                          const SizedBox(height: 8),
                          AuroraChip(
                            label: 'Load list',
                            icon: Icons.search_rounded,
                            selected: false,
                            onTap: _loadingList ? null : () {
                              setState(() => _activeRepoUrl = repo.url);
                              _loadRepo(repo);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
            const SizedBox(height: 8),
            GlassCard(
              padding: const EdgeInsets.all(12),
              radius: 18,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _repoUrl,
                      style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: 'Paste any Sora / SkyStream / Zangetsu / AnymeX repository URL',
                        hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GradientButton(
                    label: _loadingList ? 'Loading…' : 'Load list',
                    height: 40,
                    busy: _loadingList,
                    onTap: _loadingList ? null : () {
                      final url = _repoUrl.text.trim();
                      if (url.isEmpty) return;
                      setState(() => _activeRepoUrl = url);
                      _loadRepo(EcoRepoInfo(url: url, name: url, description: ''));
                    },
                  ),
                ],
              ),
            ),
            if (_listError != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_listError!, style: context.texts.bodySmall?.copyWith(color: colors.danger, fontSize: 12)),
              ),
            if (_listings.isNotEmpty) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: Text('${_activeRepoName ?? 'Repository'} listing', style: context.texts.titleMedium)),
                  Text('${_listings.length} available', style: context.texts.labelSmall?.copyWith(color: colors.muted, fontSize: 10.8)),
                ],
              ),
              const SizedBox(height: 8),
              for (final listing in _listings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassCard(
                    padding: const EdgeInsets.all(12),
                    radius: 18,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(listing.name, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                              if (listing.description.isNotEmpty)
                                Text(listing.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_isInstalled(listing))
                          MetaTag(label: 'Installed')
                        else
                          GradientButton(
                            label: _busyKey == listing.key ? 'Installing…' : 'Install',
                            height: 36,
                            busy: _busyKey == listing.key,
                            onTap: _busyKey == null ? () => _install(listing) : null,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
            for (final ecosystem in const ['sora', 'skystream', 'zangetsu', 'anymex'])
              if ((grouped[ecosystem] ?? const []).isNotEmpty) ...[
                const SizedBox(height: 20),
                SectionHeader(title: 'Installed ${labels[ecosystem] ?? ecosystem} extensions', caps: true),
                for (final entry in grouped[ecosystem]!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: GlassCard(
                      padding: const EdgeInsets.all(12),
                      radius: 18,
                      child: Row(
                        children: [
                          if ((entry.logo ?? '').isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(width: 40, height: 40, child: RemoteImage(url: entry.logo!, fallbackIcon: Icons.widgets_rounded)),
                            )
                          else
                            LetterBadge(text: entry.name, size: 40),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(entry.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                                const SizedBox(height: 2),
                                Text(
                                  '${entry.kind} · ${entry.lang}${entry.version.isEmpty ? '' : ' · v${entry.version}'}',
                                  style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 10.8),
                                ),
                              ],
                            ),
                          ),
                          if (entry.ecosystem == 'sora')
                            Pressable(
                              onTap: () => _openSettings(entry),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(Icons.tune_rounded, size: 19, color: colors.accent),
                              ),
                            ),
                          Switch(
                            value: entry.enabled,
                            onChanged: (value) async {
                              await EcoService.setEnabled(entry.key, value);
                              _refresh();
                            },
                          ),
                          Pressable(
                            onTap: () async {
                              await EcoService.remove(entry.key);
                              _refresh();
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(Icons.delete_outline_rounded, size: 20, color: colors.mutedDim),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
          ],
        ),
      ),
    );
  }
}

/// A Sora module's settings, edited the way Hikari's dialog renders them.
class _EcoSettingsSheet extends StatefulWidget {
  const _EcoSettingsSheet({required this.extension});
  final EcoExtension extension;

  @override
  State<_EcoSettingsSheet> createState() => _EcoSettingsSheetState();
}

class _EcoSettingsSheetState extends State<_EcoSettingsSheet> {
  List<EcoSettingField> _fields = const [];
  final Map<String, Object?> _draft = {};
  final Map<String, TextEditingController> _editors = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _editors.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    List<EcoSettingField> fields;
    try {
      fields = await EcoService.settingsSchema(widget.extension);
    } catch (_) {
      fields = const [];
    }
    if (!mounted) return;
    setState(() {
      _fields = fields;
      for (final field in fields) {
        final value = field.value ?? (field.type == 'switch' ? false : field.type == 'multi_select' ? <String>[] : '');
        _draft[field.key] = value;
        if (field.type == 'edit_text') {
          _editors[field.key] = TextEditingController(text: '$value');
        }
      }
      _loading = false;
    });
  }

  Future<void> _save() async {
    for (final field in _fields) {
      Object? value = _draft[field.key];
      if (field.type == 'edit_text' && _editors.containsKey(field.key)) value = _editors[field.key]!.text;
      if (value == null) continue;
      await EcoService.saveSetting(widget.extension, field, value);
    }
    if (!mounted) return;
    Navigator.of(context).maybePop();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${widget.extension.name} settings saved.')));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceHigh,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.paddingOf(context).bottom + 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('${widget.extension.name} settings', style: context.texts.titleLarge?.copyWith(fontSize: 18))),
              GlassIconButton(icon: Icons.close_rounded, size: 34, iconSize: 17, onTap: () => Navigator.of(context).maybePop()),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
            )
          else if (_fields.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('This module has no settings of its own.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
            )
          else ...[
            for (final field in _fields) ...[
              const SizedBox(height: 12),
              Text(field.title, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
              if (field.summary.isNotEmpty)
                Text(field.summary, style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11)),
              const SizedBox(height: 6),
              if (field.type == 'switch')
                Switch(
                  value: _draft[field.key] == true,
                  onChanged: (value) => setState(() => _draft[field.key] = value),
                )
              else if (field.type == 'edit_text')
                TextField(
                  controller: _editors[field.key],
                  style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: colors.bgSoft,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                )
              else if (field.type == 'list')
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < field.entries.length; i++)
                      AuroraChip(
                        label: field.entries[i],
                        selected: _draft[field.key] == (i < field.entryValues.length ? field.entryValues[i] : field.entries[i]),
                        onTap: () => setState(() => _draft[field.key] = i < field.entryValues.length ? field.entryValues[i] : field.entries[i]),
                      ),
                  ],
                )
              else if (field.type == 'multi_select')
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < field.entries.length; i++)
                      Builder(builder: (context) {
                        final option = i < field.entryValues.length ? field.entryValues[i] : field.entries[i];
                        final selected = (_draft[field.key] is List) && (_draft[field.key] as List).map((entry) => '$entry').contains(option);
                        return AuroraChip(
                          label: field.entries[i],
                          selected: selected,
                          onTap: () {
                            final list = (_draft[field.key] is List) ? [...(_draft[field.key] as List).map((entry) => '$entry')] : <String>[];
                            if (selected) {
                              list.remove(option);
                            } else if (!list.contains(option)) {
                              list.add(option);
                            }
                            setState(() => _draft[field.key] = list);
                          },
                        );
                      }),
                  ],
                ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: GradientButton(label: 'Save', expand: true, onTap: _save)),
                const SizedBox(width: 10),
                Expanded(
                  child: GradientButton(label: 'Cancel', muted: true, expand: true, onTap: () => Navigator.of(context).maybePop()),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
