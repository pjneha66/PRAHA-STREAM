import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../services/global_audio.dart';
import '../services/radio_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';

/// Radio — SomaFM's curated channels and Radio Browser's community directory,
/// ported from the React app's Radio tab. Plays through audioplayers; one
/// station at a time, with favourites, recents and your own stream URLs kept
/// on the device.
class RadioScreen extends StatefulWidget {
  const RadioScreen({super.key});

  @override
  State<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends State<RadioScreen> {
  final RadioService _service = RadioService();
  AudioPlayer get _player => GlobalAudio.instance.player;
  final TextEditingController _search = TextEditingController();
  StreamSubscription<PlayerState>? _stateSub;
  Timer? _debounce;

  String _category = 'featured';
  List<RadioStation> _stations = const [];
  bool _loading = true;
  String? _error;
  bool _searchMode = false;
  int _requestToken = 0;

  RadioStation? _playing;
  bool _connecting = false;
  bool _playingAudio = false;
  String? _playError;

  @override
  void initState() {
    super.initState();
    _stateSub = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        _playingAudio = state == PlayerState.playing;
        if (!_connecting && (state == PlayerState.stopped || state == PlayerState.completed)) {
          _playingAudio = false;
        }
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCategory('featured');
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _stateSub?.cancel();
    _service.dispose();
    _search.dispose();
    super.dispose();
  }

  bool _isLocalCategory(String id) => id == 'favorites' || id == 'recents' || id == 'custom';

  Future<void> _loadCategory(String id) async {
    _debounce?.cancel();
    _search.clear();
    _searchMode = false;
    setState(() {
      _category = id;
      _error = null;
      _loading = !_isLocalCategory(id);
      if (_isLocalCategory(id)) _stations = const [];
    });
    if (_isLocalCategory(id)) return;
    final token = ++_requestToken;
    try {
      final stations = await _service.browse(id);
      if (!mounted || token != _requestToken) return;
      setState(() {
        _stations = stations;
        _loading = false;
        if (stations.isEmpty) _error = 'No stations answered for this category.';
      });
    } catch (error) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _loading = false;
        _error = error is RadioException ? error.message : 'Radio could not be loaded.';
      });
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 420), () {
      final query = _search.text.trim();
      if (query.isEmpty) {
        _loadCategory(_category);
      } else {
        _runSearch(query);
      }
    });
    setState(() {});
  }

  Future<void> _runSearch(String query) async {
    final token = ++_requestToken;
    setState(() {
      _searchMode = true;
      _loading = true;
      _error = null;
    });
    try {
      final stations = await _service.search(query);
      if (!mounted || token != _requestToken) return;
      setState(() {
        _stations = stations;
        _loading = false;
        if (stations.isEmpty) _error = 'No station matched “$query”.';
      });
    } catch (error) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _loading = false;
        _error = error is RadioException ? error.message : 'The radio search could not run.';
      });
    }
  }

  Future<void> _playStation(RadioStation station) async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _playError = null;
      _playing = station;
    });
    try {
      final url = await _service.resolvePlayableUrl(station);
      await GlobalAudio.instance.playUrl(
        url,
        title: station.name,
        subtitle: station.genre.isEmpty ? 'Radio' : station.genre,
        artwork: station.logoUrl,
        live: true,
      );
      if (!mounted) return;
      context.read<AppState>().addRecentStation(station);
      setState(() => _connecting = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _playingAudio = false;
        _playError = 'Playback was refused for ${station.name}.';
      });
    }
  }

  Future<void> _stop() async {
    try {
      await GlobalAudio.instance.stop();
    } catch (_) {
      // Already stopped.
    }
    if (!mounted) return;
    setState(() {
      _playing = null;
      _playingAudio = false;
      _connecting = false;
    });
  }

  Future<void> _togglePlayback() async {
    final station = _playing;
    if (station == null) return;
    if (_playingAudio && !_connecting) {
      await _player.pause();
      if (mounted) setState(() => _playingAudio = false);
      return;
    }
    await _playStation(station);
  }

  Future<void> _addCustomDialog() async {
    final nameController = TextEditingController();
    final urlController = TextEditingController();
    final app = context.read<AppState>();
    final added = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return Dialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: colors.lineStrong)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Add a stream', style: context.texts.titleLarge),
                const SizedBox(height: 6),
                Text('A direct stream URL or an .m3u / .pls playlist link.', style: context.texts.bodySmall),
                const SizedBox(height: 14),
                _DialogField(controller: nameController, hint: 'Station name', autofocus: true),
                const SizedBox(height: 10),
                _DialogField(controller: urlController, hint: 'https://stream.example/radio.mp3'),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Pressable(
                      onTap: () => Navigator.of(context).pop(false),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Text('Cancel', style: context.texts.labelLarge?.copyWith(color: colors.muted)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GradientButton(
                      label: 'Add station',
                      height: 44,
                      onTap: () {
                        if (urlController.text.trim().isEmpty) return;
                        Navigator.of(context).pop(true);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (added == true) {
      app.addCustomStation(name: nameController.text, url: urlController.text);
    }
    nameController.dispose();
    urlController.dispose();
  }

  List<RadioStation> _visibleStations(AppState app) {
    if (_searchMode) return _stations;
    switch (_category) {
      case 'favorites':
        return app.favoriteStations;
      case 'recents':
        return app.recentStations;
      case 'custom':
        return app.customStations;
      default:
        return _stations;
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final stations = _visibleStations(app);
    final showAdd = !_searchMode && _category == 'custom';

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
                        Text('Radio', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          _searchMode
                              ? 'Search results'
                              : 'SomaFM & Radio Browser · ${stations.length} station${stations.length == 1 ? '' : 's'}',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  if (showAdd)
                    GlassIconButton(icon: Icons.add_rounded, accent: true, tooltip: 'Add a stream', onTap: _addCustomDialog),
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
                        onChanged: _onQueryChanged,
                        onSubmitted: (value) {
                          _debounce?.cancel();
                          final query = value.trim();
                          if (query.isEmpty) {
                            _loadCategory(_category);
                          } else {
                            _runSearch(query);
                          }
                        },
                        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Search stations',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                      ),
                    ),
                    if (_search.text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GlassIconButton(
                          icon: Icons.close_rounded,
                          size: 30,
                          iconSize: 15,
                          onTap: () => _loadCategory(_category),
                        ),
                      )
                    else
                      const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                itemCount: radioCategories.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final category = radioCategories[index];
                  return AuroraChip(
                    label: category.label,
                    selected: !_searchMode && _category == category.id,
                    onTap: () => _loadCategory(category.id),
                  );
                },
              ),
            ),
            Expanded(child: _buildBody(context, app, colors, stations, showAdd)),
            if (_playing != null) _MiniPlayer(
              station: _playing!,
              connecting: _connecting,
              playing: _playingAudio,
              error: _playError,
              onToggle: _togglePlayback,
              onStop: _stop,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, AppState app, PrahaColors colors, List<RadioStation> stations, bool showAdd) {
    if (_loading) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
        itemCount: 7,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, _) => const ShimmerBox(height: 68, radius: 18),
      );
    }
    if (_error != null && stations.isEmpty) {
      return EmptyState(
        icon: Icons.radio_rounded,
        title: 'Radio couldn’t load',
        message: _error!,
        action: GradientButton(
          label: 'Try again',
          icon: Icons.refresh_rounded,
          onTap: () => _searchMode ? _runSearch(_search.text.trim()) : _loadCategory(_category),
        ),
      );
    }
    if (stations.isEmpty) {
      final messages = {
        'favorites': 'Tap the heart on a station and it lands here.',
        'recents': 'Stations you play show up here for one-tap return.',
        'custom': 'Add any stream URL or .m3u/.pls link to keep it here.',
      };
      return Column(
        children: [
          if (showAdd)
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 0),
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                radius: 20,
                onTap: _addCustomDialog,
                child: Row(
                  children: [
                    Icon(Icons.add_circle_outline_rounded, color: colors.accent),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Add a stream URL', style: context.texts.titleSmall?.copyWith(fontSize: 13.5))),
                    Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
                  ],
                ),
              ),
            ),
          Expanded(
            child: EmptyState(
              icon: Icons.radio_rounded,
              title: switch (_category) {
                'favorites' => 'No favourite stations yet',
                'recents' => 'Nothing played yet',
                'custom' => 'No streams of your own',
                _ => 'No stations here',
              },
              message: messages[_category] ?? 'Pick another category or search by name.',
            ),
          ),
        ],
      );
    }
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, _playing != null ? 12 : 30),
      itemCount: stations.length + (showAdd ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (showAdd && index == 0) {
          return Reveal(
            child: GlassCard(
              padding: const EdgeInsets.all(13),
              radius: 18,
              onTap: _addCustomDialog,
              child: Row(
                children: [
                  Icon(Icons.add_circle_outline_rounded, color: colors.accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Add a stream URL', style: context.texts.titleSmall?.copyWith(fontSize: 13.2))),
                ],
              ),
            ),
          );
        }
        final station = stations[showAdd ? index - 1 : index];
        final isCurrent = _playing?.id == station.id;
        return Reveal(
          index: index > 10 ? 10 : index,
          offsetY: 10,
          child: _StationTile(
            station: station,
            current: isCurrent,
            playing: isCurrent && _playingAudio,
            favorite: app.isFavoriteStation(station.id),
            onTap: () => _playStation(station),
            onFavorite: () => app.toggleFavoriteStation(station),
            onRemove: station.source == 'custom' ? () => app.removeCustomStation(station.id) : null,
          ),
        );
      },
    );
  }
}

class _StationTile extends StatelessWidget {
  const _StationTile({
    required this.station,
    required this.current,
    required this.playing,
    required this.favorite,
    required this.onTap,
    required this.onFavorite,
    this.onRemove,
  });

  final RadioStation station;
  final bool current;
  final bool playing;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback onFavorite;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final meta = [
      if (station.genre.isNotEmpty && station.genre != 'Internet Radio') station.genre,
      if (station.country.isNotEmpty) station.country,
      if (station.bitrate > 0) '${station.bitrate}k ${station.codec}'.trim(),
    ].join(' · ');
    return GlassCard(
      padding: const EdgeInsets.all(10),
      radius: 18,
      onTap: onTap,
      border: Border.all(color: current ? colors.accent.withValues(alpha: 0.55) : colors.line),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 46,
              height: 46,
              child: RemoteImage(url: station.logoUrl ?? '', fallbackIcon: Icons.radio_rounded),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  station.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.titleSmall?.copyWith(fontSize: 13.2, color: current ? colors.accent : colors.text),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
                ],
              ],
            ),
          ),
          if (onRemove != null)
            GlassIconButton(icon: Icons.delete_outline_rounded, size: 34, iconSize: 17, tooltip: 'Remove', onTap: onRemove),
          const SizedBox(width: 4),
          Pressable(
            scale: 0.85,
            onTap: onFavorite,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded, size: 20, color: favorite ? colors.accent : colors.mutedDim),
            ),
          ),
          Icon(
            playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
            color: current ? colors.accent : colors.muted,
            size: 28,
          ),
        ],
      ),
    );
  }
}

class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({
    required this.station,
    required this.connecting,
    required this.playing,
    required this.error,
    required this.onToggle,
    required this.onStop,
  });

  final RadioStation station;
  final bool connecting;
  final bool playing;
  final String? error;
  final VoidCallback onToggle;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final status = connecting
        ? 'Connecting…'
        : (error ?? (playing ? 'On air' : 'Paused'));
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(colors: [colors.surfaceHigh, colors.surface]),
            border: Border.all(color: colors.accent.withValues(alpha: 0.35)),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 28, offset: const Offset(0, 12)),
              BoxShadow(color: colors.accent.withValues(alpha: 0.14), blurRadius: 26, offset: const Offset(0, 4)),
            ],
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: RemoteImage(url: station.logoUrl ?? '', fallbackIcon: Icons.radio_rounded),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(station.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                    const SizedBox(height: 2),
                    Text(
                      status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.texts.labelSmall?.copyWith(color: error != null ? colors.danger : colors.accent, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              if (connecting)
                const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.2))
              else
                GlassIconButton(
                  icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 40,
                  iconSize: 21,
                  accent: true,
                  tooltip: playing ? 'Pause' : 'Play',
                  onTap: onToggle,
                ),
              const SizedBox(width: 8),
              GlassIconButton(icon: Icons.close_rounded, size: 40, iconSize: 19, tooltip: 'Stop', onTap: onStop),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialogField extends StatelessWidget {
  const _DialogField({required this.controller, required this.hint, this.autofocus = false});

  final TextEditingController controller;
  final String hint;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Container(
      decoration: BoxDecoration(
        color: colors.bgSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.lineStrong),
      ),
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          hintText: hint,
          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
        ),
      ),
    );
  }
}
