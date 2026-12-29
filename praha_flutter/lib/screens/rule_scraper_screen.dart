import 'package:material_ui/material_ui.dart';

import '../models/addon.dart';
import '../models/media_item.dart';
import '../services/rule_scraper_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import 'source_playback.dart';

/// Rule sources — the Extensions tab for the JSON-rule scraper. A config is
/// the same JSON Hikari's UniversalScraper accepts (HTML selector rules, or an
/// "api" block); it is pasted once, stored locally, and then browsed like any
/// other source: catalogs → titles → Open sources.
class RuleScraperScreen extends StatefulWidget {
  const RuleScraperScreen({super.key});

  @override
  State<RuleScraperScreen> createState() => _RuleScraperScreenState();
}

class _RuleScraperScreenState extends State<RuleScraperScreen> {
  final TextEditingController _draft = TextEditingController();
  final TextEditingController _query = TextEditingController();
  List<RuleConfig> _configs = const [];
  RuleConfig? _active;
  List<RuleCatalog> _catalogs = const [];
  String _catalog = '';
  List<Map<String, dynamic>> _items = const [];
  String _busy = '';
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _draft.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final configs = await RuleScraperService.loadConfigs();
    if (!mounted) return;
    setState(() {
      _configs = configs;
      _loading = false;
    });
  }

  Future<void> _run(String label, Future<void> Function() job) async {
    setState(() {
      _busy = label;
      _error = null;
    });
    try {
      await job();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString().replaceFirst('FormatException: ', '').replaceFirst('JsSandboxException: ', ''));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _addConfig() async {
    await _run('Validating config…', () async {
      final config = RuleScraperService.parseConfig(_draft.text);
      final name = '${config['name']}';
      final id = RuleScraperService.configId(config);
      final next = [..._configs.where((entry) => entry.id != id), RuleConfig(id: id, name: name, config: config)];
      await RuleScraperService.saveConfigs(next);
      if (!mounted) return;
      setState(() {
        _configs = next;
        _active = next.lastWhere((entry) => entry.id == id);
        _draft.clear();
      });
    });
  }

  Future<void> _openConfig(RuleConfig stored) async {
    await _run('Loading catalogs…', () async {
      setState(() {
        _active = stored;
        _catalogs = const [];
      });
      final rows = await RuleScraperService.catalogs(stored.config);
      if (!mounted) return;
      setState(() {
        _catalogs = rows;
        _catalog = rows.isEmpty ? '' : rows.first.id;
        _query.clear();
        _items = const [];
      });
      if (rows.isNotEmpty) {
        final items = await RuleScraperService.browse(stored.config, rows.first.id);
        if (mounted) setState(() => _items = items);
      }
    });
  }

  Future<void> _browseCatalog(String next) async {
    final active = _active;
    if (active == null) return;
    await _run('Loading catalog…', () async {
      setState(() {
        _catalog = next;
        _query.clear();
      });
      final items = await RuleScraperService.browse(active.config, next);
      if (mounted) setState(() => _items = items);
    });
  }

  Future<void> _search() async {
    final active = _active;
    if (active == null) return;
    final term = _query.text.trim();
    if (term.isEmpty) return;
    await _run('Searching…', () async {
      final items = await RuleScraperService.search(active.config, term);
      if (mounted) setState(() => _items = items);
    });
  }

  Future<void> _openTitle(Map<String, dynamic> media) async {
    final active = _active;
    if (active == null) return;
    await _run('Opening title…', () async {
      final opened = await RuleScraperService.open(active.config, media);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => RuleTitleScreen(title: opened),
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final active = _active;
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
                      Text('Rule sources', style: context.texts.headlineMedium?.copyWith(fontSize: 23)),
                      Text(
                        'JSON-rule scrapers: paste a config (the same rules Hikari’s UniversalScraper accepts) and browse it as a source.',
                        style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GlassCard(
              padding: const EdgeInsets.all(14),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _draft,
                    maxLines: 4,
                    style: context.texts.bodySmall?.copyWith(fontSize: 12, height: 1.4),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: colors.bgSoft,
                      hintText: '{"name":"MySite","baseUrl":"https://…","search":{…},"streams":{…}}',
                      hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  GradientButton(
                    label: 'Add source',
                    icon: Icons.add_rounded,
                    height: 42,
                    expand: true,
                    busy: _busy == 'Validating config…',
                    onTap: _busy.isNotEmpty || _draft.text.trim().isEmpty ? null : _addConfig,
                  ),
                ],
              ),
            ),
            if (_busy.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_busy, style: context.texts.bodySmall?.copyWith(color: colors.accent, fontSize: 12)),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger, fontSize: 12)),
              ),
            const SizedBox(height: 14),
            if (!_loading && _configs.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('No rule sources yet — paste a config above.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
              ),
            for (final stored in _configs)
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
                            Text(stored.name, style: context.texts.titleSmall?.copyWith(fontSize: 13.4)),
                            Text(stored.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11)),
                          ],
                        ),
                      ),
                      GradientButton(
                        label: 'Browse',
                        height: 34,
                        onTap: _busy.isEmpty ? () => _openConfig(stored) : null,
                      ),
                      const SizedBox(width: 6),
                      Pressable(
                        onTap: () async {
                          final next = _configs.where((entry) => entry.id != stored.id).toList();
                          await RuleScraperService.saveConfigs(next);
                          if (!mounted) return;
                          setState(() {
                            _configs = next;
                            if (_active?.id == stored.id) {
                              _active = null;
                              _items = const [];
                              _catalogs = const [];
                            }
                          });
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
            if (active != null) ...[
              const SizedBox(height: 14),
              Text(active.name, style: context.texts.titleLarge?.copyWith(fontSize: 18)),
              const SizedBox(height: 8),
              if (_catalogs.length > 1)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final row in _catalogs)
                      AuroraChip(
                        label: row.name,
                        selected: _catalog == row.id,
                        onTap: _busy.isEmpty ? () => _browseCatalog(row.id) : null,
                      ),
                  ],
                ),
              const SizedBox(height: 10),
              GlassCard(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                radius: 16,
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, size: 18, color: colors.mutedDim),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _query,
                        onSubmitted: (_) => _search(),
                        style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Search this source',
                          hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 12.5),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy.isEmpty ? _search : null,
                      child: const Text('Search'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              if (_busy.isEmpty && _items.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('No titles returned.', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim)),
                ),
              for (final media in _items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.all(10),
                    radius: 16,
                    onTap: _busy.isEmpty ? () => _openTitle(media) : null,
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 46,
                            height: 66,
                            child: RemoteImage(url: '${media['posterUrl'] ?? ''}', fallbackIcon: Icons.movie_rounded),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${media['title'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                              const SizedBox(height: 3),
                              Text('${media['type'] ?? 'series'}', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11)),
                            ],
                          ),
                        ),
                        Text('Open sources', style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 11)),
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

/// One rule title: its details, its episodes and the streams the rules find.
class RuleTitleScreen extends StatefulWidget {
  const RuleTitleScreen({super.key, required this.title});

  final RuleTitle title;

  @override
  State<RuleTitleScreen> createState() => _RuleTitleScreenState();
}

class _RuleTitleScreenState extends State<RuleTitleScreen> {
  List<StreamSource> _streams = const [];
  bool _loading = false;
  String? _error;
  int _season = 1;
  int _episode = 1;

  Map<String, dynamic> get _media => widget.title.media;
  List<Map<String, dynamic>> get _episodes =>
      (widget.title.payload?['episodes'] is List) ? (widget.title.payload!['episodes'] as List).whereType<Map>().map((entry) => Map<String, dynamic>.from(entry)).toList() : const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final payload = widget.title.payload;
    if (payload == null) {
      setState(() => _error = 'This title carries no rule payload.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final isMovie = '${_media['type'] ?? 'series'}' == 'movie';
      final found = await RuleScraperService.streams(
        payload,
        season: isMovie ? null : _season,
        episode: isMovie ? null : _episode,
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
        _error = error.toString().replaceFirst('JsSandboxException: ', '');
      });
    }
  }

  List<int> get _seasons {
    final out = <int>{};
    for (final episode in _episodes) {
      out.add((episode['season'] as num?)?.toInt() ?? 1);
    }
    return out.toList()..sort();
  }

  List<int> get _episodeNumbers {
    final out = <int>[];
    for (final episode in _episodes) {
      if (((episode['season'] as num?)?.toInt() ?? 1) != _season) continue;
      out.add((episode['number'] as num?)?.toInt() ?? 0);
    }
    return out..sort();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final media = _media;
    final asMediaItem = MediaItem.tryFromEngine({
      ...media,
      'type': '${media['type'] ?? 'series'}',
    });
    final isSeries = '${media['type'] ?? 'series'}' != 'movie';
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
                Expanded(child: Text('${media['title'] ?? 'Title'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge)),
              ],
            ),
            const SizedBox(height: 14),
            if (asMediaItem != null) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 92,
                      height: 132,
                      child: RemoteImage(url: asMediaItem.posterUrl, fallbackIcon: Icons.movie_rounded),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${media['title'] ?? ''}', style: context.texts.titleLarge?.copyWith(fontSize: 17)),
                        if ('${media['overview'] ?? ''}'.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text('${media['overview']}', maxLines: 5, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            if (isSeries && _episodes.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final season in _seasons)
                    AuroraChip(
                      label: 'Season $season',
                      selected: _season == season,
                      onTap: () => setState(() {
                        _season = season;
                        final numbers = _episodeNumbers;
                        _episode = numbers.isEmpty ? 1 : numbers.first;
                        _load();
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final number in _episodeNumbers)
                    AuroraChip(
                      label: 'E$number',
                      selected: _episode == number,
                      onTap: () {
                        setState(() => _episode = number);
                        _load();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
              )
            else if (_error != null)
              Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger, fontSize: 12))
            else
              for (final stream in _streams)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    radius: 16,
                    onTap: asMediaItem == null
                        ? null
                        : () => playStreamSources(
                              context,
                              _streams,
                              asMediaItem,
                              episodeLabel: isSeries ? 'S$_season · E$_episode' : null,
                            ),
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
