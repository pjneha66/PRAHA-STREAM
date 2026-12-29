import 'package:material_ui/material_ui.dart';

import '../services/nuvio_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/shimmer.dart';

/// Nuvio repositories: install a manifest URL, see and toggle its scrapers,
/// update or remove it. The scrapers themselves run in the JS sandbox when a
/// title's sources are fetched.
class NuvioScreen extends StatefulWidget {
  const NuvioScreen({super.key});

  @override
  State<NuvioScreen> createState() => _NuvioScreenState();
}

class _NuvioScreenState extends State<NuvioScreen> {
  final NuvioService _service = NuvioService();
  List<NuvioRepository> _repos = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _busyId;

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
    final repos = await _service.repositories();
    if (!mounted) return;
    setState(() {
      _repos = repos;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return AlertDialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Add Nuvio repository', style: context.texts.titleLarge?.copyWith(fontSize: 19)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paste the repository URL. Its manifest.json and scraper scripts are downloaded and kept on this device.',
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
                  hintText: 'https://…/manifest.json',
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
            TextButton(onPressed: () => Navigator.of(context).pop(controller.text.trim()), child: Text('Install', style: context.texts.labelLarge?.copyWith(color: colors.accent))),
          ],
        );
      },
    );
    controller.dispose();
    if (url == null || url.isEmpty || !mounted) return;
    await _install(url);
  }

  Future<void> _install(String url) async {
    setState(() {
      _busy = true;
      _busyId = url;
      _error = null;
    });
    try {
      final repos = await _service.install(url);
      if (!mounted) return;
      setState(() {
        _repos = repos;
        _busy = false;
        _busyId = null;
      });
    } on NuvioException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyId = null;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyId = null;
        _error = 'The repository could not be installed.';
      });
    }
  }

  Future<void> _remove(NuvioRepository repo) async {
    final repos = await _service.remove(repo.manifestUrl);
    if (mounted) setState(() => _repos = repos);
  }

  Future<void> _toggleRepo(NuvioRepository repo, bool enabled) async {
    final repos = await _service.setRepositoryEnabled(repo.manifestUrl, enabled);
    if (mounted) setState(() => _repos = repos);
  }

  Future<void> _toggleScraper(String id, bool enabled) async {
    final repos = await _service.setScraperEnabled(id, enabled);
    if (mounted) setState(() => _repos = repos);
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
                        Text('Nuvio scrapers', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          'Scraper repositories · scores are added to every source list',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.add_rounded, size: 40, iconSize: 20, tooltip: 'Add repository', onTap: _busy ? null : _add),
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
                  ? const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 0), child: Column(children: [ShimmerBox(height: 110, radius: 20), SizedBox(height: 10), ShimmerBox(height: 110, radius: 20)]))
                  : _repos.isEmpty
                      ? EmptyState(
                          icon: Icons.travel_explore_rounded,
                          title: 'No Nuvio repositories yet',
                          message: 'Add a Nuvio repository manifest URL and its scrapers add extra sources to every title, running in the JS sandbox.',
                          action: GradientButton(label: 'Add repository', icon: Icons.add_rounded, onTap: _add),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 40),
                          itemCount: _repos.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final repo = _repos[index];
                            final updating = _busy && _busyId == repo.manifestUrl;
                            return GlassCard(
                              padding: const EdgeInsets.all(14),
                              radius: 22,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(repo.name, style: context.texts.titleMedium?.copyWith(fontSize: 15)),
                                            const SizedBox(height: 2),
                                            Text(
                                              [
                                                'v${repo.version}',
                                                if (repo.author != null && repo.author!.isNotEmpty) repo.author!,
                                                '${repo.scrapers.length} scraper${repo.scrapers.length == 1 ? '' : 's'}',
                                              ].join(' · '),
                                              style: context.texts.labelSmall?.copyWith(color: colors.muted, fontSize: 10.6),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Switch(value: repo.enabled, onChanged: (value) => _toggleRepo(repo, value)),
                                    ],
                                  ),
                                  if ((repo.description ?? '').isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(repo.description!, style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5, height: 1.35)),
                                  ],
                                  const SizedBox(height: 10),
                                  for (final scraper in repo.scrapers)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Row(
                                        children: [
                                          Icon(
                                            scraper.enabled ? Icons.check_circle_rounded : Icons.circle_outlined,
                                            size: 15,
                                            color: scraper.enabled ? colors.accent : colors.mutedDim,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(scraper.name, style: context.texts.titleSmall?.copyWith(fontSize: 12.5)),
                                                Text(
                                                  [
                                                    scraper.supportedTypes.join('/'),
                                                    if ((scraper.language ?? '').isNotEmpty) scraper.language!,
                                                    if ((scraper.description ?? '').isNotEmpty) scraper.description!,
                                                  ].join(' · '),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Switch(
                                            value: scraper.enabled,
                                            onChanged: scraper.manifestEnabled ? (value) => _toggleScraper(scraper.id, value) : null,
                                          ),
                                        ],
                                      ),
                                    ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      _SmallButton(
                                        label: updating ? 'Updating…' : 'Update',
                                        icon: Icons.refresh_rounded,
                                        onTap: updating ? null : () => _install(repo.manifestUrl),
                                      ),
                                      const SizedBox(width: 8),
                                      _SmallButton(label: 'Remove', icon: Icons.delete_outline_rounded, onTap: () => _remove(repo)),
                                    ],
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

class _SmallButton extends StatelessWidget {
  const _SmallButton({required this.label, required this.icon, this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: colors.surfaceHigh.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: colors.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: onTap == null ? colors.mutedDim : colors.accent),
            const SizedBox(width: 5),
            Text(label, style: context.texts.labelSmall?.copyWith(color: colors.text, fontSize: 10.5)),
          ],
        ),
      ),
    );
  }
}
