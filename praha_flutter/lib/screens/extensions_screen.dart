import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/addon.dart';
import '../services/addon_client.dart';
import '../services/app_state.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';

const List<({String name, String url, String description})> _suggestedAddons = [
  (
    name: 'Cinemeta',
    url: 'https://v3-cinemeta.strem.io/manifest.json',
    description: 'Stremio’s open metadata catalog — catalogs, episodes and ids.',
  ),
  (
    name: 'Torrentio',
    url: 'https://torrentio.strem.fun/manifest.json',
    description: 'Torrent sources ranked by seeds, size and quality (debrid optional).',
  ),
  (
    name: 'OpenSubtitles v3',
    url: 'https://opensubtitles-v3.strem.io/manifest.json',
    description: 'Subtitle streams for nearly every title.',
  ),
];

/// Extensions: install, toggle and remove Stremio-compatible addons. Any addon
/// implementing the manifest + stream endpoints works, so a pasted URL is the
/// only gate.
class ExtensionsScreen extends StatefulWidget {
  const ExtensionsScreen({super.key});

  @override
  State<ExtensionsScreen> createState() => _ExtensionsScreenState();
}

class _ExtensionsScreenState extends State<ExtensionsScreen> {
  final TextEditingController _url = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _install(String rawUrl, {bool clearField = true}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final client = AddonClient();
    try {
      final addon = await client.fetchManifest(rawUrl);
      if (!mounted) return;
      final app = context.read<AppState>();
      final existed = app.hasAddon(addon.manifestUrl);
      app.addAddon(addon);
      if (clearField) _url.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(existed ? '${addon.name} is already installed — re-enabled.' : '${addon.name} installed')),
      );
    } on AddonException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not install that addon. Check the URL and your connection.');
    } finally {
      client.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final addons = app.addons;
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
                Expanded(child: Text('Extensions', style: context.texts.headlineMedium?.copyWith(fontSize: 24))),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text('Stremio addons supply streams for every title. Installed addons are asked in parallel and ranked best-first.', style: context.texts.bodySmall),
            ),
            const SizedBox(height: 20),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              glow: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Add by URL', style: context.texts.titleMedium),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.bgSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _error != null ? colors.danger : colors.lineStrong),
                    ),
                    child: TextField(
                      controller: _url,
                      enabled: !_busy,
                      style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        hintText: 'https://addon.example.com/manifest.json',
                        hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
                      ),
                      onSubmitted: (value) => _install(value),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
                  ],
                  const SizedBox(height: 12),
                  GradientButton(
                    label: 'Install addon',
                    icon: Icons.add_link_rounded,
                    busy: _busy,
                    expand: true,
                    onTap: () => _install(_url.text),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 26),
            SectionHeader(title: 'Installed', caps: true),
            if (addons.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH, vertical: 4),
                child: Text('Nothing installed yet. Start with one of the suggestions below.', style: context.texts.bodySmall),
              )
            else
              for (final addon in addons)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _AddonCard(
                    addon: addon,
                    onToggle: (value) => app.updateAddon(addon.copyWith(enabled: value)),
                    onRemove: () => app.removeAddon(addon.manifestUrl),
                  ),
                ),
            const SizedBox(height: 22),
            SectionHeader(title: 'Suggested', caps: true),
            for (final suggestion in _suggestedAddons)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  padding: const EdgeInsets.all(12),
                  radius: 20,
                  onTap: _busy ? null : () => _install(suggestion.url),
                  child: Row(
                    children: [
                      LetterBadge(text: suggestion.name, size: 42),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(suggestion.name, style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                            const SizedBox(height: 2),
                            Text(suggestion.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.2)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        app.hasAddon(suggestion.url) ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                        color: app.hasAddon(suggestion.url) ? colors.accent : colors.muted,
                        size: 26,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AddonCard extends StatelessWidget {
  const _AddonCard({required this.addon, required this.onToggle, required this.onRemove});

  final Addon addon;
  final ValueChanged<bool> onToggle;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GlassCard(
      padding: const EdgeInsets.all(12),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LetterBadge(text: addon.name, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(addon.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                        ),
                        if (addon.version.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Text('v${addon.version}', style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10)),
                        ],
                      ],
                    ),
                    if (addon.description.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(addon.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.2)),
                    ],
                  ],
                ),
              ),
              Switch(
                value: addon.enabled,
                onChanged: onToggle,
              ),
              Pressable(
                onTap: onRemove,
                scale: 0.88,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(Icons.delete_outline_rounded, color: colors.mutedDim, size: 21),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final type in addon.types.take(4)) MetaTag(label: type),
              for (final resource in addon.resources.take(4)) MetaTag(label: resource),
              if (addon.catalogs.isNotEmpty) MetaTag(label: '${addon.catalogs.length} catalog${addon.catalogs.length == 1 ? '' : 's'}'),
            ],
          ),
        ],
      ),
    );
  }
}
