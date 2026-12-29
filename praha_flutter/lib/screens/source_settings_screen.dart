import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../services/debrid_service.dart';
import '../services/film_engines.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';

/// Settings → Sources: the VyseTV film/TV scrapers with per-source switches,
/// PlayTorrio's embed scrapers, and the debrid provider that turns a torrent
/// into a direct stream before TorrServer is asked.
class SourceSettingsScreen extends StatefulWidget {
  const SourceSettingsScreen({super.key});

  @override
  State<SourceSettingsScreen> createState() => _SourceSettingsScreenState();
}

class _SourceSettingsScreenState extends State<SourceSettingsScreen> {
  List<FilmSourceInfo> _sources = const [];
  bool _loading = true;
  String? _error;
  late TextEditingController _debridKey;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _debridKey = TextEditingController(text: app.settings.debridKey);
    _loadSources();
  }

  @override
  void dispose() {
    _debridKey.dispose();
    super.dispose();
  }

  Future<void> _loadSources() async {
    try {
      final sources = await FilmEngines.sources();
      if (!mounted) return;
      setState(() {
        _sources = sources;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'The scraper engine could not start: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final app = context.watch<AppState>();
    final settings = app.settings;
    final disabled = settings.disabledFilmSources.toSet();
    final enabledCount = _sources.where((source) => !disabled.contains(source.id)).length;

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 40),
          children: [
            Row(
              children: [
                GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                const SizedBox(width: 12),
                Expanded(child: Text('Sources', style: context.texts.headlineMedium?.copyWith(fontSize: 24))),
              ],
            ),
            const SizedBox(height: 4),
            Text('Scrapers, debrid and the source-priority chain.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
            const SizedBox(height: 18),
            const SectionHeader(title: 'Film & TV scrapers', caps: true),
            GlassCard(
              padding: EdgeInsets.zero,
              radius: 20,
              child: Column(
                children: [
                  SwitchListTile(
                    value: settings.useFilmScrapers,
                    onChanged: app.setUseFilmScrapers,
                    title: Text('VyseTV scrapers', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                    subtitle: Text(
                      _loading ? 'Loading sources…' : '$enabledCount of ${_sources.length} sources enabled · asked first',
                      style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5),
                    ),
                  ),
                  Divider(color: colors.line, height: 1, indent: 16),
                  SwitchListTile(
                    value: settings.usePlaytorrio,
                    onChanged: app.setUsePlaytorrio,
                    title: Text('PlayTorrio embed scrapers', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                    subtitle: Text(
                      'MovieNight, Videasy, VidLink and the rest',
                      style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
              )
            else if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
              )
            else ...[
              Row(
                children: [
                  Expanded(child: Text('Per-source switches', style: context.texts.titleSmall?.copyWith(fontSize: 13.5))),
                  TextButton(
                    onPressed: () {
                      for (final source in _sources) {
                        app.setFilmSourceEnabled(source.id, true);
                      }
                    },
                    child: const Text('Enable all'),
                  ),
                  TextButton(
                    onPressed: () {
                      for (final source in _sources) {
                        app.setFilmSourceEnabled(source.id, false);
                      }
                    },
                    child: const Text('None'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              GlassCard(
                padding: EdgeInsets.zero,
                radius: 20,
                child: Column(
                  children: [
                    for (var i = 0; i < _sources.length; i++) ...[
                      if (i > 0) Divider(color: colors.line, height: 1, indent: 16),
                      SwitchListTile(
                        value: !disabled.contains(_sources[i].id),
                        onChanged: (value) => app.setFilmSourceEnabled(_sources[i].id, value),
                        title: Text(_sources[i].name, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                        subtitle: Text(
                          [
                            _sources[i].note,
                            if (_sources[i].filmsOnly) 'Films only',
                            if (_sources[i].showsOnly) 'Shows only',
                            if (_sources[i].animeOnly) 'Anime only',
                          ].where((part) => part.isNotEmpty).join(' · '),
                          style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 22),
            const SectionHeader(title: 'Debrid', caps: true),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Turns a magnet or infoHash into a direct stream before TorrServer is asked.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final provider in const ['none', 'realdebrid', 'alldebrid', 'torbox', 'premiumize'])
                        AuroraChip(
                          label: debridLabel(provider),
                          selected: settings.debridProvider == provider,
                          onTap: () => app.setDebrid(provider, _debridKey.text),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _debridKey,
                    obscureText: true,
                    style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                    decoration: InputDecoration(
                      labelText: 'API key / token',
                      hintText: 'Paste your ${debridLabel(settings.debridProvider)} key',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  GradientButton(
                    label: 'Save debrid',
                    icon: Icons.save_rounded,
                    height: 42,
                    onTap: () {
                      app.setDebrid(settings.debridProvider, _debridKey.text);
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Debrid settings saved.')));
                    },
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
