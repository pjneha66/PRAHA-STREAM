import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/addon.dart';
import '../models/media_item.dart';
import '../navigation.dart';
import '../services/addon_client.dart';
import '../services/app_state.dart';
import '../services/shorts_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/poster_card.dart';
import '../widgets/shimmer.dart';
import 'extensions_screen.dart';
import 'stream_sheet.dart';

/// Shorts — the short-film catalogs of the addons already installed. A catalog
/// counts when its type is `shorts` or its id or name says "short"; the VyseTV
/// public-domain example addon is offered as a one-tap install.
class ShortsScreen extends StatefulWidget {
  const ShortsScreen({super.key});

  @override
  State<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends State<ShortsScreen> {
  final AddonClient _client = AddonClient();
  final Set<String> _requested = {};
  final Set<String> _upgrading = {};
  final Map<String, List<MediaItem>> _items = {};
  final Map<String, bool> _rowLoading = {};
  final Map<String, String> _rowErrors = {};
  List<ShortsRow> _rows = const [];
  String _lastSignature = '\u0000';
  bool _installingExample = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final addons = context.watch<AppState>().addons;
    final signature = addons
        .map((a) => '${a.manifestUrl}:${a.enabled}:${a.catalogDefs.length}:${a.catalogs.length}')
        .join('|');
    if (signature != _lastSignature) {
      _lastSignature = signature;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _sync();
      });
    }
  }

  @override
  void dispose() {
    _client.dispose();
    super.dispose();
  }

  void _sync() {
    final addons = context.read<AppState>().addons;
    final rows = shortsCatalogs(addons);
    setState(() => _rows = rows);
    for (final row in rows) {
      final key = _rowKey(row);
      if (!_requested.contains(key)) {
        _requested.add(key);
        _fetchRow(row, key);
      }
    }
    // Older stored addons kept only catalog labels; upgrade them so their
    // shorts catalogs become requestable.
    for (final addon in addons) {
      if (addon.supportsCatalog && addon.catalogDefs.isEmpty && addon.catalogs.isNotEmpty) {
        _upgradeAddon(addon);
      }
    }
  }

  String _rowKey(ShortsRow row) => '${row.addon.manifestUrl}:${row.catalog.id}';

  Future<void> _upgradeAddon(Addon addon) async {
    if (_upgrading.contains(addon.manifestUrl)) return;
    _upgrading.add(addon.manifestUrl);
    try {
      final refreshed = await _client.fetchManifest(addon.manifestUrl);
      if (!mounted) return;
      context.read<AppState>().updateAddon(refreshed.copyWith(enabled: addon.enabled));
    } catch (_) {
      // Keep the old record; a manual reinstall fixes it later.
    }
  }

  Future<void> _fetchRow(ShortsRow row, String key) async {
    setState(() {
      _rowLoading[key] = true;
      _rowErrors.remove(key);
    });
    try {
      final items = await _client.fetchCatalog(
        row.addon,
        type: row.catalog.type,
        id: row.catalog.id,
      );
      if (!mounted) return;
      setState(() {
        _items[key] = items;
        _rowLoading[key] = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _rowLoading[key] = false;
        _rowErrors[key] = error is AddonException ? error.message : 'This catalog could not be loaded.';
      });
    }
  }

  void _retry(ShortsRow row) {
    final key = _rowKey(row);
    _fetchRow(row, key);
  }

  Future<void> _installExample() async {
    if (_installingExample) return;
    setState(() => _installingExample = true);
    try {
      final addon = await _client.fetchManifest(shortsAddonUrl);
      if (!mounted) return;
      context.read<AppState>().addAddon(addon);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${addon.name} added — its shorts appear here')),
        );
      }
    } on AddonException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not add the example addon.')));
      }
    } finally {
      if (mounted) setState(() => _installingExample = false);
    }
  }

  void _open(MediaItem item) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StreamSheet(media: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(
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
                      Text('Shorts', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                      Text(
                        _rows.isEmpty
                            ? 'Short films from your addons'
                            : '${_rows.length} catalog${_rows.length == 1 ? '' : 's'} from your addons',
                        style: context.texts.bodySmall?.copyWith(color: colors.muted),
                      ),
                    ],
                  ),
                ),
                GlassIconButton(
                  icon: Icons.extension_rounded,
                  tooltip: 'Manage extensions',
                  onTap: () => Navigator.of(context).push(prahaRoute(const ExtensionsScreen())),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody(context, colors)),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, PrahaColors colors) {
    if (_rows.isEmpty) {
      return EmptyState(
        icon: Icons.movie_creation_rounded,
        title: 'No shorts catalogs yet',
        message: 'Install an addon with a shorts catalog — or add the VyseTV public-domain example, which lists silent shorts and classic films from a public repository.',
        action: Column(
          children: [
            GradientButton(
              label: 'Add Public Domain Classics',
              icon: Icons.add_rounded,
              busy: _installingExample,
              onTap: _installingExample ? null : _installExample,
            ),
            const SizedBox(height: 8),
            GradientButton(
              label: 'Manage extensions',
              muted: true,
              height: 44,
              onTap: () => Navigator.of(context).push(prahaRoute(const ExtensionsScreen())),
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(top: 10, bottom: 40),
      children: [
        for (final row in _rows) _buildRow(context, colors, row),
        if (_rows.length <= 2)
          Padding(
            padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
            child: GlassCard(
              padding: const EdgeInsets.all(14),
              radius: 20,
              onTap: _installingExample ? null : _installExample,
              child: Row(
                children: [
                  Icon(Icons.movie_filter_rounded, color: colors.accent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Add Public Domain Classics (VyseTV example) for silent shorts and classic films.',
                      style: context.texts.bodySmall?.copyWith(color: colors.muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.add_circle_outline_rounded, color: colors.accent, size: 22),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRow(BuildContext context, PrahaColors colors, ShortsRow row) {
    final key = _rowKey(row);
    final loading = _rowLoading[key] ?? false;
    final error = _rowErrors[key];
    final items = _items[key] ?? const <MediaItem>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: row.title, trailing: row.addon.name),
          if (loading)
            const SkeletonRow(height: 250)
          else if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                radius: 18,
                onTap: () => _retry(row),
                child: Row(
                  children: [
                    Icon(Icons.error_outline_rounded, color: colors.danger, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(error, style: context.texts.bodySmall)),
                    Text('Retry', style: context.texts.labelMedium?.copyWith(color: colors.accent)),
                  ],
                ),
              ),
            )
          else if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
              child: Text('Nothing listed in this catalog right now.', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim)),
            )
          else
            SizedBox(
              height: 252,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return PosterCard(
                    item: item,
                    width: 130,
                    revealIndex: index > 8 ? 8 : index,
                    onTap: () => _open(item),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
