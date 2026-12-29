import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/media_item.dart';
import '../navigation.dart';
import '../services/app_state.dart';
import '../services/tmdb_client.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';

/// Aurora Pick — PRAHA's own mood picker. Choose a type, how much time you
/// have and a genre; the aurora then settles on one well-rated title instead
/// of an endless scroll.
class AuroraPickSheet extends StatefulWidget {
  const AuroraPickSheet({super.key});

  @override
  State<AuroraPickSheet> createState() => _AuroraPickSheetState();
}

class _AuroraPickSheetState extends State<AuroraPickSheet> {
  static const _timeOptions = <({String label, int? minutes})>[
    (label: 'Any length', minutes: null),
    (label: '≤ 45m', minutes: 45),
    (label: '≤ 90m', minutes: 90),
    (label: '≤ 2h', minutes: 120),
  ];

  static const _popularGenres = [
    'Action',
    'Adventure',
    'Animation',
    'Comedy',
    'Crime',
    'Documentary',
    'Drama',
    'Fantasy',
    'Horror',
    'Mystery',
    'Romance',
    'Science Fiction',
    'Thriller',
  ];

  MediaType? _type;
  int? _maxRuntime;
  Genre? _genre;
  List<Genre> _genres = const [];

  bool _spinning = false;
  MediaItem? _result;
  String? _error;
  bool _genresRequested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_genresRequested) {
      _genresRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadGenres());
    }
  }

  Future<void> _loadGenres() async {
    final tmdb = context.read<AppState>().tmdb;
    if (tmdb == null) return;
    try {
      final movieGenres = await tmdb.genres(MediaType.movie);
      if (!mounted) return;
      final byName = {for (final g in movieGenres) g.name: g};
      final picks = <Genre>[
        for (final name in _popularGenres)
          if (byName[name] != null) byName[name]!,
      ];
      setState(() => _genres = picks);
    } catch (_) {
      // Genre chips are optional; the picker still works without them.
    }
  }

  Future<void> _pick() async {
    if (_spinning) return;
    final tmdb = context.read<AppState>().tmdb;
    if (tmdb == null) {
      setState(() => _error = 'Connect your TMDB key on Home first.');
      return;
    }
    setState(() {
      _spinning = true;
      _error = null;
      _result = null;
    });
    final started = DateTime.now();
    try {
      final wantMovie = _type == null || _type == MediaType.movie;
      final wantTv = _type == null || _type == MediaType.tv;
      final futures = <Future<List<MediaItem>>>[];
      if (wantMovie) {
        futures.add(tmdb.discoverPick(type: MediaType.movie, maxRuntime: _maxRuntime, genreId: _genre?.id));
      }
      if (wantTv) {
        // A runtime ceiling only applies to films, so series are unfiltered.
        futures.add(tmdb.discoverPick(type: MediaType.tv, genreId: _genre?.id));
      }
      final lists = await Future.wait(futures);
      final pool = <MediaItem>[];
      final seen = <String>{};
      for (final list in lists) {
        for (final item in list) {
          if (seen.add(item.key)) pool.add(item);
        }
      }
      // Hold the spin for a beat so the reveal reads as a deliberate choice.
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      if (elapsed < 1150) await Future.delayed(Duration(milliseconds: 1150 - elapsed));
      if (!mounted) return;
      if (pool.isEmpty) {
        setState(() {
          _spinning = false;
          _error = 'Nothing matched those filters — try widening them.';
        });
        return;
      }
      pool.shuffle(Random());
      setState(() {
        _spinning = false;
        _result = pool.first;
      });
    } on TmdbException catch (error) {
      if (mounted) {
        setState(() {
          _spinning = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _spinning = false;
          _error = 'The aurora lost its signal. Check your connection and try again.';
        });
      }
    }
  }

  void _openResult() {
    final item = _result;
    if (item == null) return;
    final navigator = Navigator.of(context);
    navigator.pop();
    openDetails(navigator.context, item);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: colors.bgSoft,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
            border: Border.all(color: colors.lineStrong),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 40, offset: const Offset(0, -10)),
            ],
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.mutedDim.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: colors.accentGradient,
                        boxShadow: [BoxShadow(color: colors.accent.withValues(alpha: 0.35), blurRadius: 20, offset: const Offset(0, 6))],
                      ),
                      child: Icon(Icons.auto_awesome_rounded, color: colors.accentInk, size: 21),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Aurora Pick', style: context.texts.titleLarge),
                          Text('Tell it the mood — it chooses one great title.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                        ],
                      ),
                    ),
                    GlassIconButton(
                      icon: Icons.close_rounded,
                      size: 38,
                      iconSize: 18,
                      tooltip: 'Close',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
                  children: [
                    Text('I feel like', style: context.texts.labelMedium?.copyWith(color: colors.mutedDim)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AuroraChip(
                          label: 'Surprise me',
                          icon: Icons.shuffle_rounded,
                          selected: _type == null,
                          onTap: () => setState(() => _type = null),
                        ),
                        AuroraChip(
                          label: 'A movie',
                          icon: Icons.movie_rounded,
                          selected: _type == MediaType.movie,
                          onTap: () => setState(() => _type = MediaType.movie),
                        ),
                        AuroraChip(
                          label: 'A series',
                          icon: Icons.tv_rounded,
                          selected: _type == MediaType.tv,
                          onTap: () => setState(() => _type = MediaType.tv),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text('How much time', style: context.texts.labelMedium?.copyWith(color: colors.mutedDim)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final option in _timeOptions)
                          AuroraChip(
                            label: option.label,
                            selected: _maxRuntime == option.minutes,
                            onTap: () => setState(() {
                              _maxRuntime = option.minutes;
                              if (option.minutes != null && _type == MediaType.tv) _type = MediaType.movie;
                            }),
                          ),
                      ],
                    ),
                    if (_genres.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text('Genre', style: context.texts.labelMedium?.copyWith(color: colors.mutedDim)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          AuroraChip(label: 'Anything', selected: _genre == null, onTap: () => setState(() => _genre = null)),
                          for (final genre in _genres)
                            AuroraChip(
                              label: genre.name,
                              selected: _genre?.id == genre.id,
                              onTap: () => setState(() => _genre = _genre?.id == genre.id ? null : genre),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 22),
                    _PickStage(
                      spinning: _spinning,
                      result: _result,
                      error: _error,
                      onOpen: _openResult,
                    ),
                    const SizedBox(height: 22),
                    GradientButton(
                      label: _spinning
                          ? 'Listening to the aurora…'
                          : (_result == null ? 'Pick for me' : 'Pick another'),
                      icon: Icons.auto_awesome_rounded,
                      busy: _spinning,
                      expand: true,
                      height: 54,
                      onTap: _pick,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PickStage extends StatefulWidget {
  const _PickStage({required this.spinning, required this.result, required this.error, required this.onOpen});

  final bool spinning;
  final MediaItem? result;
  final String? error;
  final VoidCallback onOpen;

  @override
  State<_PickStage> createState() => _PickStageState();
}

class _PickStageState extends State<_PickStage> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.spinning && !context.reduceMotion) {
      if (!_controller.isAnimating) _controller.repeat();
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void didUpdateWidget(_PickStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning && !context.reduceMotion) {
      if (!_controller.isAnimating) _controller.repeat();
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    if (widget.spinning) {
      return SizedBox(
        height: 300,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _controller,
                builder: (context, child) => Transform.rotate(
                  angle: _controller.value * 2 * pi,
                  child: Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: SweepGradient(
                        colors: [
                          colors.accent.withValues(alpha: 0.0),
                          colors.accent.withValues(alpha: 0.9),
                          colors.accentAlt,
                          colors.accent.withValues(alpha: 0.0),
                        ],
                      ),
                      boxShadow: [BoxShadow(color: colors.accent.withValues(alpha: 0.25), blurRadius: 36)],
                    ),
                    child: Container(
                      margin: const EdgeInsets.all(5),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: colors.bgSoft),
                      child: Icon(Icons.auto_awesome_rounded, color: colors.accent, size: 36),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text('Reading the mood…', style: context.texts.titleMedium),
              const SizedBox(height: 4),
              Text('Settling on one great pick', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
            ],
          ),
        ),
      );
    }
    if (widget.error != null) {
      return GlassCard(
        padding: const EdgeInsets.all(18),
        radius: 22,
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: colors.danger, size: 22),
            const SizedBox(width: 10),
            Expanded(child: Text(widget.error!, style: context.texts.bodyMedium)),
          ],
        ),
      );
    }
    final result = widget.result;
    if (result == null) {
      return SizedBox(
        height: 240,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [colors.accent.withValues(alpha: 0.18), colors.accentAlt.withValues(alpha: 0.08)],
                  ),
                  border: Border.all(color: colors.accent.withValues(alpha: 0.3)),
                  boxShadow: [BoxShadow(color: colors.accent.withValues(alpha: 0.16), blurRadius: 34)],
                ),
                child: Icon(Icons.auto_awesome_rounded, color: colors.accent, size: 34),
              ),
              const SizedBox(height: 16),
              Text('No endless scrolling tonight.', style: context.texts.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Aurora weighs rating, genre and length, then picks one.',
                textAlign: TextAlign.center,
                style: context.texts.bodySmall?.copyWith(color: colors.muted),
              ),
            ],
          ),
        ),
      );
    }
    return Reveal(
      child: GlassCard(
        padding: const EdgeInsets.all(16),
        radius: 24,
        glow: true,
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [BoxShadow(color: colors.accent.withValues(alpha: 0.3), blurRadius: 30, offset: const Offset(0, 12))],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: SizedBox(
                      width: 118,
                      height: 177,
                      child: RemoteImage(url: result.posterUrl, fallbackIcon: Icons.movie_creation_outlined),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded, color: colors.accent, size: 15),
                          const SizedBox(width: 5),
                          Text(
                            'TONIGHT’S PICK',
                            style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 9.5, letterSpacing: 1.1, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(result.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 19, height: 1.15)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (result.voteAverage > 0) RatingPill(value: result.voteAverage, compact: true),
                          if (result.year.isNotEmpty) MetaTag(label: result.year),
                          MetaTag(label: result.typeLabel),
                        ],
                      ),
                      if (result.overview.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          result.overview,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: context.texts.bodySmall?.copyWith(color: colors.muted, height: 1.45),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: GradientButton(
                    label: 'Open details',
                    icon: Icons.open_in_new_rounded,
                    height: 46,
                    expand: true,
                    onTap: widget.onOpen,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
