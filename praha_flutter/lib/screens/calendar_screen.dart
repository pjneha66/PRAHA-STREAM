import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../navigation.dart';
import '../services/app_state.dart';
import '../services/calendar_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/remote_image.dart';
import '../widgets/shimmer.dart';

/// Release Calendar — upcoming anime episodes (SIMKL) and films / airing
/// series (TMDB), grouped by day with Today/Tomorrow labels, like the React
/// app's Calendar tab.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const _tabs = [('anime', 'Anime'), ('movies', 'Movies'), ('series', 'Series')];

  String _tab = 'anime';
  String _region = 'US';
  final Map<String, List<CalendarDayGroup>> _groups = {};
  final Set<String> _loading = {};
  final Map<String, String> _errors = {};

  String _cacheKey(String tab) => '$tab|${tab == 'anime' ? '' : _region}';

  Future<void> _load(String tab) async {
    final key = _cacheKey(tab);
    if (_loading.contains(key)) return;
    if (_groups.containsKey(key)) return;
    setState(() {
      _loading.add(key);
      _errors.remove(key);
    });
    final service = CalendarService(tmdbApiKey: context.read<AppState>().tmdbKey);
    try {
      final groups = tab == 'anime'
          ? await service.animeCalendar()
          : await service.tmdbCalendar(tab == 'movies' ? 'movie' : 'tv', _region);
      if (!mounted) return;
      setState(() {
        _groups[key] = groups;
        _loading.remove(key);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading.remove(key);
        _errors[key] = error is CalendarException ? error.message : 'The calendar could not be loaded.';
      });
    } finally {
      service.dispose();
    }
  }

  void _selectTab(String tab) {
    setState(() => _tab = tab);
    _load(tab);
  }

  void _selectRegion(String region) {
    if (_region == region) return;
    setState(() {
      _region = region;
      _groups.remove(_cacheKey(_tab));
    });
    _load(_tab);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load('anime');
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final key = _cacheKey(_tab);
    final groups = _groups[key] ?? const <CalendarDayGroup>[];
    final loading = _loading.contains(key);
    final error = _errors[key];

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
                        Text('Release Calendar', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          _tab == 'anime' ? 'Anime episodes from SIMKL' : 'Upcoming ${_tab == 'movies' ? 'films' : 'series'} from TMDB',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: colors.surfaceHigh.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: colors.line),
                ),
                child: Row(
                  children: [
                    for (final tab in _tabs)
                      Expanded(
                        child: _SegmentButton(
                          label: tab.$2,
                          selected: _tab == tab.$1,
                          onTap: () => _selectTab(tab.$1),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_tab != 'anime') ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                  itemCount: calendarCountries.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final country = calendarCountries[index];
                    return AuroraChip(
                      label: country[1],
                      selected: _region == country[0],
                      onTap: () => _selectRegion(country[0]),
                    );
                  },
                ),
              ),
            ],
            Expanded(child: _buildBody(context, colors, groups, loading, error, key)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, PrahaColors colors, List<CalendarDayGroup> groups, bool loading, String? error, String key) {
    if (loading && groups.isEmpty) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 30),
        itemCount: 6,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const ShimmerBox(height: 82, radius: 20),
      );
    }
    if (error != null && groups.isEmpty) {
      return EmptyState(
        icon: Icons.calendar_month_rounded,
        title: 'Calendar couldn’t load',
        message: error,
        action: GradientButton(
          label: 'Try again',
          icon: Icons.refresh_rounded,
          onTap: () {
            setState(() {
              _errors.remove(key);
              _loading.remove(key);
            });
            _load(_tab);
          },
        ),
      );
    }
    if (groups.isEmpty) {
      return const EmptyState(
        icon: Icons.calendar_month_rounded,
        title: 'Nothing scheduled',
        message: 'No upcoming releases came back for this page. Try another tab or region.',
      );
    }
    return ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 40),
      children: [
        for (final group in groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 8),
            child: Text(
              group.label,
              style: context.texts.titleMedium?.copyWith(
                color: group.label.startsWith('Today') || group.label.startsWith('Tomorrow') ? colors.accent : colors.text,
                fontSize: 13.5,
              ),
            ),
          ),
          for (final entry in group.entries)
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 8),
              child: _EntryCard(entry: entry),
            ),
        ],
      ],
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({required this.entry});

  final CalendarEntry entry;

  String _time(DateTime date) {
    final h = date.hour.toString().padLeft(2, '0');
    final m = date.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final media = entry.media;
    final subtitleParts = <String>[
      if (entry.kind == 'anime') ...[
        if (entry.episode != null) 'Episode ${entry.episode}',
        _time(entry.date),
      ],
      if (entry.blurb != null && entry.blurb!.isNotEmpty) entry.blurb!,
    ];
    final subtitle = subtitleParts.join(' · ');
    final content = Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 52,
              height: 76,
              child: RemoteImage(
                url: entry.posterUrl ?? '',
                fallbackIcon: entry.kind == 'anime' ? Icons.animation_rounded : Icons.movie_creation_outlined,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 2),
                Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.4, height: 1.25)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
                ],
                if (entry.genres.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [for (final genre in entry.genres.take(3)) MetaTag(label: genre)],
                  ),
                ],
              ],
            ),
          ),
          if (media != null) Padding(padding: const EdgeInsets.only(top: 24), child: Icon(Icons.chevron_right_rounded, color: colors.mutedDim)),
        ],
      ),
    );
    return GlassCard(
      padding: EdgeInsets.zero,
      radius: 20,
      onTap: media == null ? null : () => openDetails(context, media),
      child: content,
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: selected ? colors.accentGradient : null,
        ),
        child: Text(
          label,
          style: context.texts.labelLarge?.copyWith(
            color: selected ? colors.accentInk : colors.muted,
            fontSize: 13,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
