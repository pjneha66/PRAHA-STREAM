import 'package:material_ui/material_ui.dart';

import '../models/addon.dart';
import '../models/media_item.dart';
import '../services/eco_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import 'ecosystems_screen.dart';
import 'source_playback.dart';

/// Browsing the installed extension ecosystems' catalogs: the Explore tab's
/// rows for Sora, SkyStream and Zangetsu (the movies/series surfaces) and the
/// AnymeX anime ones. Each extension is one selectable source; its rows or its
/// search results show as cards, and a card opens its episodes and streams.
class EcoExplorerScreen extends StatefulWidget {
  const EcoExplorerScreen({super.key});

  @override
  State<EcoExplorerScreen> createState() => _EcoExplorerScreenState();
}

class _EcoExplorerScreenState extends State<EcoExplorerScreen> {
  final TextEditingController _search = TextEditingController();
  List<EcoExtension> _extensions = const [];
  EcoExtension? _active;
  List<EcoRow> _rows = const [];
  bool _loadingRows = false;
  String? _rowsError;
  List<MediaItem> _results = const [];
  bool _searching = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadExtensions());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadExtensions() async {
    final installed = await EcoService.list();
    final usable = installed
        .where((entry) => entry.enabled && !(entry.ecosystem == 'anymex' && entry.kind == 'manga'))
        .toList();
    if (!mounted) return;
    final next = (usable.any((entry) => entry.key == _active?.key)) ? _active : (usable.isEmpty ? null : usable.first);
    setState(() {
      _extensions = usable;
      _active = next;
      _loading = false;
    });
    if (next != null) await _loadRows(next);
  }

  Future<void> _loadRows(EcoExtension extension) async {
    setState(() {
      _loadingRows = true;
      _rowsError = null;
      _rows = const [];
      _results = const [];
    });
    try {
      final rows = await EcoService.browseRows(extension);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loadingRows = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingRows = false;
        _rowsError = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _runSearch(String value) async {
    final active = _active;
    final term = value.trim();
    if (active == null || term.isEmpty) return;
    setState(() => _searching = true);
    try {
      final items = await EcoService.search(active, term);
      if (mounted) setState(() => _results = items);
    } catch (_) {
      if (mounted) setState(() => _results = const []);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _openMedia(MediaItem item) {
    final active = _active;
    if (active == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EcoTitleScreen(extension: active, item: item),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final active = _active;
    final searching = _search.text.trim().isNotEmpty;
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
                        Text('Ecosystem sources', style: context.texts.headlineMedium?.copyWith(fontSize: 23)),
                        Text(
                          'Sora · SkyStream · Zangetsu · AnymeX',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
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
                      icon: Icons.hub_rounded,
                      title: 'No extension sources installed',
                      message: 'Install Sora, SkyStream, Zangetsu or AnymeX extensions to browse their catalogs here.',
                      action: GradientButton(
                        label: 'Manage sources',
                        icon: Icons.extension_rounded,
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EcosystemsScreen()));
                          if (mounted) _loadExtensions();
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
                      label: '${entry.name} — ${entry.ecosystemLabel}',
                      selected: entry.key == active?.key,
                      onTap: () {
                        setState(() => _active = entry);
                        _search.clear();
                        _loadRows(entry);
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
                          onSubmitted: _runSearch,
                          onChanged: (_) => setState(() {}),
                          style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: 'Search ${active?.name ?? 'this source'}',
                            hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 12.5),
                          ),
                        ),
                      ),
                      if (_search.text.isNotEmpty)
                        Pressable(
                          onTap: () {
                            _search.clear();
                            setState(() => _results = const []);
                          },
                          child: Icon(Icons.close_rounded, size: 18, color: colors.mutedDim),
                        )
                      else
                        Pressable(
                          onTap: () => _runSearch(_search.text),
                          child: Icon(Icons.arrow_forward_rounded, size: 18, color: colors.accent),
                        ),
                    ],
                  ),
                ),
              ),
              if (_loadingRows || _searching)
                Padding(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Loading…', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                  ),
                ),
              if (_rowsError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
                  child: Text(_rowsError!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
                ),
              Expanded(
                child: searching
                    ? _itemsGrid(_results)
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 30),
                        children: [
                          for (final row in _rows) ...[
                            Text(row.title, style: context.texts.titleMedium?.copyWith(fontSize: 15)),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 204,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: row.items.length,
                                separatorBuilder: (_, _) => const SizedBox(width: 10),
                                itemBuilder: (context, index) => _card(row.items[index]),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                        ],
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _itemsGrid(List<MediaItem> items) {
    final colors = context.praha;
    if (items.isEmpty && !_searching) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text('No results on this source.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 30),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 12,
        crossAxisSpacing: 10,
        childAspectRatio: 0.56,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) => _card(items[index], fill: true),
    );
  }

  Widget _card(MediaItem item, {bool fill = false}) {
    final colors = context.praha;
    final width = fill ? null : 112.0;
    return Pressable(
      onTap: () => _openMedia(item),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: RemoteImage(url: item.posterUrl, fallbackIcon: Icons.movie_rounded),
              ),
            ),
            const SizedBox(height: 5),
            Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.labelMedium?.copyWith(fontSize: 11.5)),
            if (item.year.isNotEmpty)
              Text(item.year, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}

/// One ecosystem title: its details, the episode picker for a series and the
/// streams the extension finds.
class EcoTitleScreen extends StatefulWidget {
  const EcoTitleScreen({super.key, required this.extension, required this.item});

  final EcoExtension extension;
  final MediaItem item;

  @override
  State<EcoTitleScreen> createState() => _EcoTitleScreenState();
}

class _EcoTitleScreenState extends State<EcoTitleScreen> {
  List<StreamSource> _streams = const [];
  List<Map<String, dynamic>> _episodes = const [];
  bool _loading = false;
  String? _error;
  int _season = 1;
  int _episode = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final ownId = widget.item.providerMediaId ?? widget.item.stremioIdOverride ?? '';
    if (widget.item.type == MediaType.tv && widget.extension.ecosystem == 'anymex' && ownId.isNotEmpty) {
      try {
        final episodes = await EcoService.episodes(widget.extension, ownId);
        if (!mounted) return;
        if (episodes.isNotEmpty) {
          final picked = episodes.first;
          setState(() {
            _episodes = episodes;
            _season = (picked['season'] as num?)?.toInt() ?? 1;
            _episode = (picked['number'] as num?)?.toInt() ?? 1;
          });
        }
      } catch (_) {
        // Fall back to the season/episode fields.
      }
    }
    await _loadStreams();
  }

  Future<void> _loadStreams() async {
    final ownId = widget.item.providerMediaId ?? widget.item.stremioIdOverride ?? '';
    final isSeries = widget.item.type == MediaType.tv;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final found = await EcoService.streams(
        widget.extension,
        title: widget.item.title,
        ownId: ownId,
        season: isSeries ? _season : null,
        episode: isSeries ? _episode : null,
      );
      if (!mounted) return;
      setState(() {
        _streams = found;
        _loading = false;
        if (found.isEmpty) _error = 'No playable sources for this title.';
      });
    } catch (error) {
      if (!mounted) return;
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
    final item = widget.item;
    final isSeries = item.type == MediaType.tv;
    final episodeLabel = isSeries ? 'S$_season · E$_episode' : null;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset > 0 ? 8 : 14, PrahaSpace.pageH, 36),
          children: [
            Row(
              children: [
                GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                const SizedBox(width: 12),
                Expanded(child: Text(widget.extension.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleMedium)),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 96,
                    height: 140,
                    child: RemoteImage(url: item.posterUrl, fallbackIcon: Icons.movie_rounded),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title, style: context.texts.titleLarge?.copyWith(fontSize: 18)),
                      if (item.overview.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(item.overview, maxLines: 5, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (isSeries) ...[
              const SizedBox(height: 14),
              if (_episodes.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final ep in _episodes.take(60))
                      AuroraChip(
                        label: 'E${ep['number'] ?? ''}',
                        selected: (ep['season'] as num?)?.toInt() == _season && (ep['number'] as num?)?.toInt() == _episode,
                        onTap: () {
                          setState(() {
                            _season = (ep['season'] as num?)?.toInt() ?? 1;
                            _episode = (ep['number'] as num?)?.toInt() ?? 1;
                          });
                          _loadStreams();
                        },
                      ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        keyboardType: TextInputType.number,
                        style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                        decoration: const InputDecoration(labelText: 'Season', isDense: true),
                        onSubmitted: (value) {
                          _season = int.tryParse(value) ?? 1;
                          _loadStreams();
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        keyboardType: TextInputType.number,
                        style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                        decoration: const InputDecoration(labelText: 'Episode', isDense: true),
                        onSubmitted: (value) {
                          _episode = int.tryParse(value) ?? 1;
                          _loadStreams();
                        },
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger, fontSize: 12)),
              )
            else
              for (final stream in _streams)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    radius: 16,
                    onTap: () => playStreamSources(context, _streams, item, episodeLabel: episodeLabel),
                    child: Row(
                      children: [
                        Icon(Icons.play_arrow_rounded, size: 20, color: colors.accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            stream.title ?? stream.addonName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.texts.titleSmall?.copyWith(fontSize: 12.8),
                          ),
                        ),
                        Text(stream.addonName, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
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
