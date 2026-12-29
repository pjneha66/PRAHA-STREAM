import 'package:material_ui/material_ui.dart';

import '../services/plugin_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';

/// Plugin repositories — repo.json, scraper lists and Vega manifests. Install
/// a repository link, refresh it, toggle the repository or any plugin, and the
/// enabled plugins feed the normal source list.
class PluginBrowserScreen extends StatefulWidget {
  const PluginBrowserScreen({super.key});

  @override
  State<PluginBrowserScreen> createState() => _PluginBrowserScreenState();
}

class _PluginBrowserScreenState extends State<PluginBrowserScreen> {
  final PluginService _service = PluginService();
  final TextEditingController _url = TextEditingController();
  List<PluginRepoInfo> _repos = const [];
  bool _loading = true;
  bool _busy = false;
  String? _busyUrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repos = await _service.repositories();
    if (!mounted) return;
    setState(() {
      _repos = repos;
      _loading = false;
    });
  }

  Future<void> _install([String? value]) async {
    final link = (value ?? _url.text).trim();
    if (link.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = await _service.install(link);
      if (!mounted) return;
      _url.clear();
      setState(() => _busy = false);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Installed ${repo.name} · ${repo.plugins.length} plugin${repo.plugins.length == 1 ? '' : 's'}.')));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _refresh(PluginRepoInfo repo) async {
    if (_busyUrl != null) return;
    setState(() {
      _busyUrl = repo.url;
      _error = null;
    });
    try {
      await _service.refresh(repo);
      if (!mounted) return;
      setState(() => _busyUrl = null);
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busyUrl = null;
        _error = error.toString().replaceFirst('JsSandboxException: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Plugin repositories', style: context.texts.headlineMedium?.copyWith(fontSize: 23)),
                        Text('JS plugins · scraper lists · Vega providers', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: colors.surface.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.line),
                      ),
                      child: TextField(
                        controller: _url,
                        keyboardType: TextInputType.url,
                        onSubmitted: _install,
                        style: context.texts.bodyLarge?.copyWith(fontSize: 13),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.link_rounded, size: 18, color: colors.mutedDim),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                          hintText: 'Repository link (repo.json / list / manifest)',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 12.5),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GradientButton(label: _busy ? 'Installing…' : 'Add', height: 44, busy: _busy, onTap: _busy ? null : _install),
                ],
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
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _repos.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 30),
                          children: const [
                            EmptyState(
                              icon: Icons.extension_rounded,
                              title: 'No plugin repositories',
                              message: 'Paste a repository link above. Enabled plugins are asked for streams alongside the built-in scrapers.',
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 34),
                          itemCount: _repos.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final repo = _repos[index];
                            return GlassCard(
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
                                            Text(repo.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 14)),
                                            const SizedBox(height: 3),
                                            Text(
                                              '${repo.kindLabel} · ${repo.enabledPluginCount}/${repo.plugins.length} enabled',
                                              style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Switch(value: repo.enabled, onChanged: (value) async {
                                        await _service.setRepoEnabled(repo.url, value);
                                        _load();
                                      }),
                                      IconButton(
                                        icon: _busyUrl == repo.url
                                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                            : Icon(Icons.refresh_rounded, size: 19, color: colors.accent),
                                        tooltip: 'Refresh',
                                        onPressed: _busyUrl == null ? () => _refresh(repo) : null,
                                      ),
                                      IconButton(
                                        icon: Icon(Icons.delete_outline_rounded, size: 19, color: colors.muted),
                                        tooltip: 'Remove',
                                        onPressed: () async {
                                          await _service.remove(repo.url);
                                          _load();
                                        },
                                      ),
                                    ],
                                  ),
                                  if (repo.plugins.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text('This repository listed no plugins.', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5)),
                                    )
                                  else ...[
                                    const SizedBox(height: 6),
                                    for (final plugin in repo.plugins) ...[
                                      Divider(color: colors.line, height: 1),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 6),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    plugin.version.isEmpty ? plugin.name : '${plugin.name} · ${plugin.version}',
                                                    maxLines: 2,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: context.texts.titleSmall?.copyWith(fontSize: 12.8),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    [
                                                      plugin.kindLabel,
                                                      ...plugin.types,
                                                      if (plugin.catalogs.isNotEmpty) '${plugin.catalogs.length} catalog${plugin.catalogs.length == 1 ? '' : 's'}',
                                                      if (plugin.note.isNotEmpty) plugin.note,
                                                    ].join(' · '),
                                                    maxLines: 2,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 10.8),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Switch(
                                              value: plugin.enabled,
                                              onChanged: repo.enabled
                                                  ? (value) async {
                                                      await _service.setPluginEnabled(repo.url, plugin.id, value);
                                                      _load();
                                                    }
                                                  : null,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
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
