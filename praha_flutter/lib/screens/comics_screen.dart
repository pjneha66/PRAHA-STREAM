import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../navigation.dart';
import '../services/comics_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'comic_detail_screen.dart';
import 'extra_reading_screen.dart';

/// Comics — Comick's multi-source search (one NDJSON batch per upstream
/// source), chapter lists and a vertical chapter reader.
class ComicsScreen extends StatefulWidget {
  const ComicsScreen({super.key});

  @override
  State<ComicsScreen> createState() => _ComicsScreenState();
}

class _ComicsScreenState extends State<ComicsScreen> {
  final ComicsService _service = ComicsService();
  final TextEditingController _search = TextEditingController();
  String _source = '';
  List<ComickSeries> _results = const [];
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _service.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _runSearch([String? query]) async {
    final term = (query ?? _search.text).trim();
    if (term.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _searched = true;
      _results = const [];
    });
    try {
      final results = await _service.search(term, subSource: _source.isEmpty ? null : _source);
      if (!mounted) return;
      setState(() {
        _results = results;
        _loading = false;
      });
    } on ComicsException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Comics couldn’t search right now. Check your connection and try again.';
      });
    }
  }

  Future<void> _pickSource() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => _SourceSheet(selected: _source),
    );
    if (picked == null || !mounted) return;
    setState(() => _source = picked);
    if (_search.text.trim().isNotEmpty) _runSearch();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final sourceName = _source.isEmpty
        ? 'All sources'
        : ComicsService.sourceOptions.firstWhere((s) => s.id == _source, orElse: () => (id: _source, name: _source)).name;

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
                        Text('Comics', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text('Comick · multi-source search and chapter reader', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                  GlassIconButton(
                    icon: Icons.local_library_rounded,
                    tooltip: 'More comic sources',
                    onTap: () => Navigator.of(context).push(prahaRoute(const ExtraReadingScreen(kind: 'comic'))),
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
                        textInputAction: TextInputAction.search,
                        onSubmitted: (value) => _runSearch(value),
                        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Search comics by title',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                      ),
                    ),
                    GlassIconButton(icon: Icons.arrow_forward_rounded, size: 34, iconSize: 16, tooltip: 'Search', onTap: () => _runSearch()),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AuroraChip(
                        label: sourceName,
                        icon: Icons.tune_rounded,
                        selected: _source.isNotEmpty,
                        onTap: _pickSource,
                      ),
                    ),
                  ),
                  if (_loading) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                ],
              ),
            ),
            Expanded(child: _buildBody(colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PrahaColors colors) {
    if (_loading && _results.isEmpty) {
      return const Padding(padding: EdgeInsets.only(top: 10), child: SkeletonGrid(count: 9));
    }
    if (_error != null) {
      return EmptyState(
        icon: Icons.auto_stories_rounded,
        title: 'Comics couldn’t load',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: () => _runSearch()),
      );
    }
    if (!_searched) {
      return EmptyState(
        icon: Icons.auto_stories_rounded,
        title: 'Search Comick',
        message: 'Type a comic title above. Every active upstream source is searched at once, and the results are grouped by source.',
      );
    }
    if (_results.isEmpty) {
      return const EmptyState(
        icon: Icons.search_off_rounded,
        title: 'No comics found',
        message: 'Try a shorter title, or choose a single source from the filter.',
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 30),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 10),
          child: Text('${_results.length} results', style: context.texts.titleLarge?.copyWith(fontSize: 18)),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
          gridDelegate: posterGridDelegate,
          itemCount: _results.length,
          itemBuilder: (context, index) {
            final series = _results[index];
            return Reveal(
              index: index > 10 ? 10 : index,
              offsetY: 12,
              child: _ComicCard(
                series: series,
                onTap: () => Navigator.of(context).push(prahaRoute(ComicDetailScreen(series: series))),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ComicCard extends StatelessWidget {
  const _ComicCard({required this.series, required this.onTap});
  final ComickSeries series;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Pressable(
      onTap: onTap,
      scale: 0.95,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.line),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 20, offset: const Offset(0, 10))],
              ),
              child: RemoteImage(
                url: series.cover ?? '',
                radius: BorderRadius.circular(17),
                fallbackIcon: Icons.auto_stories_rounded,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(series.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.4, height: 1.25)),
          const SizedBox(height: 2),
          Text(
            series.sourceLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 10.3),
          ),
        ],
      ),
    );
  }
}

class _SourceSheet extends StatefulWidget {
  const _SourceSheet({required this.selected});
  final String selected;

  @override
  State<_SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends State<_SourceSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final sources = ComicsService.sourceOptions
        .where((s) => _query.isEmpty || s.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 42, height: 4, decoration: BoxDecoration(color: colors.mutedDim.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(99))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(
                children: [
                  Expanded(child: Text('Comic source', style: context.texts.titleLarge)),
                  GlassIconButton(icon: Icons.close_rounded, size: 34, iconSize: 16, onTap: () => Navigator.of(context).pop()),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                onChanged: (value) => setState(() => _query = value.trim()),
                style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: colors.surface.withValues(alpha: 0.9),
                  hintText: 'Filter sources',
                  hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.line)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.line)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                children: [
                  _sourceRow(context, 'All sources', 'Search every active upstream', '', widget.selected.isEmpty),
                  for (final source in sources)
                    _sourceRow(context, source.name, source.id, source.id, widget.selected == source.id),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sourceRow(BuildContext context, String label, String subtitle, String value, bool selected) {
    final colors = context.praha;
    return Pressable(
      onTap: () => Navigator.of(context).pop(value),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? colors.accent.withValues(alpha: 0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.texts.titleSmall?.copyWith(fontSize: 13, color: selected ? colors.accent : colors.text)),
                  Text(subtitle, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.2)),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle_rounded, color: colors.accent, size: 18),
          ],
        ),
      ),
    );
  }
}
