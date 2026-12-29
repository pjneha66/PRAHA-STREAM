import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';

import '../services/global_audio.dart';
import '../services/music_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';

/// Music — Audius's free, full-length catalog: trending by genre, search, and
/// a queue player that rolls on to the next track when one finishes.
class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key});

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  final MusicService _service = MusicService();
  AudioPlayer get _player => GlobalAudio.instance.player;
  final TextEditingController _search = TextEditingController();
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<void>? _completeSub;
  Timer? _debounce;

  List<MusicTrack> _tracks = const [];
  bool _loading = true;
  String? _error;
  String _genre = MusicService.genres.first;
  String _query = '';
  int _token = 0;

  List<MusicTrack> _queue = const [];
  int _currentIndex = -1;
  bool _connecting = false;
  bool _playingAudio = false;
  String? _playError;

  MusicTrack? get _current => _currentIndex >= 0 && _currentIndex < _queue.length ? _queue[_currentIndex] : null;

  @override
  void initState() {
    super.initState();
    _stateSub = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _playingAudio = state == PlayerState.playing);
    });
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      if (_currentIndex + 1 < _queue.length) {
        _playAt(_currentIndex + 1);
      } else {
        setState(() => _playingAudio = false);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _stateSub?.cancel();
    _completeSub?.cancel();
    _service.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = ++_token;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tracks = _query.isEmpty ? await _service.trending(genre: _genre) : await _service.search(_query);
      if (!mounted || token != _token) return;
      setState(() {
        _tracks = tracks;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = error is MusicException ? error.message : 'Audius could not be loaded.';
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      _query = _search.text.trim();
      _load();
    });
    setState(() {});
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    _query = '';
    _load();
  }

  void _selectGenre(String genre) {
    if (_genre == genre) return;
    setState(() => _genre = genre);
    _load();
  }

  Future<void> _playAt(int index) async {
    if (index < 0 || index >= _queue.length) return;
    final track = _queue[index];
    setState(() {
      _connecting = true;
      _playError = null;
      _currentIndex = index;
    });
    try {
      await GlobalAudio.instance.playUrl(
        track.streamUrl,
        title: track.title,
        subtitle: track.artist,
        artwork: track.artworkUrl,
      );
      if (!mounted) return;
      setState(() => _connecting = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _playingAudio = false;
        _playError = 'Playback was refused for this track.';
      });
    }
  }

  Future<void> _playTrack(MusicTrack track) async {
    _queue = List.of(_tracks);
    await _playAt(_queue.indexWhere((t) => t.id == track.id));
  }

  Future<void> _togglePlayback() async {
    if (_currentIndex < 0) return;
    if (_playingAudio && !_connecting) {
      await _player.pause();
      if (mounted) setState(() => _playingAudio = false);
      return;
    }
    await _playAt(_currentIndex);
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
                        Text('Music', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text('Audius · free full tracks, no sign-in', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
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
                        onChanged: _onSearchChanged,
                        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Search tracks or artists',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                      ),
                    ),
                    if (_search.text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GlassIconButton(icon: Icons.close_rounded, size: 30, iconSize: 15, onTap: _clearSearch),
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
                itemCount: MusicService.genres.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final genre = MusicService.genres[index];
                  return AuroraChip(
                    label: genre,
                    selected: _query.isEmpty && _genre == genre,
                    onTap: () {
                      if (_query.isNotEmpty) {
                        _debounce?.cancel();
                        _search.clear();
                        _query = '';
                      }
                      _selectGenre(genre);
                    },
                  );
                },
              ),
            ),
            Expanded(child: _buildBody(colors)),
            if (_current != null) _MusicMiniPlayer(
              track: _current!,
              connecting: _connecting,
              playing: _playingAudio,
              error: _playError,
              hasPrev: _currentIndex > 0,
              hasNext: _currentIndex + 1 < _queue.length,
              onToggle: _togglePlayback,
              onPrev: () => _playAt(_currentIndex - 1),
              onNext: () => _playAt(_currentIndex + 1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PrahaColors colors) {
    if (_loading && _tracks.isEmpty) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
        itemCount: 7,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, _) => const ShimmerBox(height: 64, radius: 18),
      );
    }
    if (_error != null && _tracks.isEmpty) {
      return EmptyState(
        icon: Icons.music_note_rounded,
        title: 'Music couldn’t load',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
      );
    }
    if (_tracks.isEmpty) {
      return EmptyState(
        icon: Icons.music_note_rounded,
        title: _query.isEmpty ? 'No tracks here' : 'No tracks match “$_query”',
        message: _query.isEmpty ? 'Pick another genre.' : 'Try the artist or a shorter title.',
      );
    }
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, _current != null ? 12 : 30),
      itemCount: _tracks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final track = _tracks[index];
        final isCurrent = _current?.id == track.id;
        final meta = [
          track.artist,
          if (track.genre.isNotEmpty) track.genre,
          if (track.durationLabel.isNotEmpty) track.durationLabel,
        ].join(' · ');
        return Reveal(
          index: index > 10 ? 10 : index,
          offsetY: 10,
          child: GlassCard(
            padding: const EdgeInsets.all(10),
            radius: 18,
            border: Border.all(color: isCurrent ? colors.accent.withValues(alpha: 0.55) : colors.line),
            onTap: () => _playTrack(track),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 46,
                    height: 46,
                    child: RemoteImage(url: track.artworkUrl ?? '', fallbackIcon: Icons.music_note_rounded),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.texts.titleSmall?.copyWith(fontSize: 13.2, color: isCurrent ? colors.accent : colors.text),
                      ),
                      const SizedBox(height: 2),
                      Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  isCurrent && _playingAudio ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                  color: isCurrent ? colors.accent : colors.muted,
                  size: 28,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MusicMiniPlayer extends StatelessWidget {
  const _MusicMiniPlayer({
    required this.track,
    required this.connecting,
    required this.playing,
    required this.error,
    required this.hasPrev,
    required this.hasNext,
    required this.onToggle,
    required this.onPrev,
    required this.onNext,
  });

  final MusicTrack track;
  final bool connecting;
  final bool playing;
  final String? error;
  final bool hasPrev;
  final bool hasNext;
  final VoidCallback onToggle;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final status = connecting ? 'Connecting…' : (error ?? (playing ? 'Playing' : 'Paused'));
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
                  child: RemoteImage(url: track.artworkUrl ?? '', fallbackIcon: Icons.music_note_rounded),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.8)),
                    const SizedBox(height: 2),
                    Text(
                      '$status · ${track.artist}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.texts.labelSmall?.copyWith(color: error != null ? colors.danger : colors.accent, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              GlassIconButton(icon: Icons.skip_previous_rounded, size: 36, iconSize: 18, tooltip: 'Previous', onTap: hasPrev ? onPrev : null),
              const SizedBox(width: 4),
              if (connecting)
                const SizedBox(width: 34, height: 34, child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
              else
                GlassIconButton(
                  icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 40,
                  iconSize: 21,
                  accent: true,
                  tooltip: playing ? 'Pause' : 'Play',
                  onTap: onToggle,
                ),
              const SizedBox(width: 4),
              GlassIconButton(icon: Icons.skip_next_rounded, size: 36, iconSize: 18, tooltip: 'Next', onTap: hasNext ? onNext : null),
            ],
          ),
        ),
      ),
    );
  }
}
