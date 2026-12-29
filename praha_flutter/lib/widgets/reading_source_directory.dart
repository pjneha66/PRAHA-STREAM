import 'package:material_ui/material_ui.dart';

import '../services/books_extra_service.dart';
import '../theme/praha_theme.dart';
import 'glass.dart';
import 'pressable.dart';

/// A repository's source directory: the Kotatsu Redo, LNReader and IReader
/// indexes, listed under the reader that can open them — the ones PRAHA has a
/// reader for are buttons, the rest are catalog entries.
class ReadingSourceDirectory extends StatefulWidget {
  const ReadingSourceDirectory({
    super.key,
    required this.repository,
    required this.label,
    this.readers = const {},
    this.adultMode,
    this.onAdultMode,
    this.collapseListings = false,
    this.initiallyOpen = false,
  });

  final String repository;
  final String label;
  final Map<String, VoidCallback> readers;
  final String? adultMode;
  final ValueChanged<String>? onAdultMode;
  final bool collapseListings;
  final bool initiallyOpen;

  @override
  State<ReadingSourceDirectory> createState() => _ReadingSourceDirectoryState();
}

class _ReadingSourceDirectoryState extends State<ReadingSourceDirectory> {
  static const int _pageSize = 30;

  final TextEditingController _filter = TextEditingController();
  bool _open = false;
  bool _loading = false;
  bool _error = false;
  List<ReadingCatalogSource>? _sources;
  int _limit = _pageSize;

  @override
  void initState() {
    super.initState();
    _open = widget.initiallyOpen;
    if (_open) WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final sources = await BooksExtraService.readingCatalog(widget.repository);
      if (!mounted) return;
      setState(() {
        _sources = sources;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  void _toggle() {
    setState(() => _open = !_open);
    if (_open && _sources == null && !_loading && !_error) _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final adultMode = widget.adultMode ?? 'off';
    final term = _filter.text.trim().toLowerCase();
    final sources = _sources;
    final visible = (sources ?? const <ReadingCatalogSource>[]).where((source) {
      final adultLabel = source.adult;
      final modeOk = adultMode == 'on' || adultLabel == (adultMode == 'only');
      return modeOk && source.name.toLowerCase().contains(term);
    }).toList();
    final readerNames = widget.readers.keys.toList();
    final playableNames = (widget.collapseListings && sources == null ? readerNames : visible.map((source) => source.name).toList())
        .where((name) => widget.readers.containsKey(name) && adultMode != 'only' && name.toLowerCase().contains(term))
        .toList();
    final listingNames = visible.map((source) => source.name).where((name) => !widget.readers.containsKey(name)).toList();

    return GlassCard(
      padding: const EdgeInsets.all(12),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pressable(
            onTap: _toggle,
            child: Row(
              children: [
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: colors.muted),
                const SizedBox(width: 8),
                Expanded(child: Text('${widget.label} source directory', style: context.texts.titleSmall?.copyWith(fontSize: 12.8))),
                if (sources != null) MetaTag(label: '${sources.length}'),
              ],
            ),
          ),
          if (_open) ...[
            const SizedBox(height: 8),
            if (widget.onAdultMode != null && adultMode != 'off') ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final mode in const [
                    (id: 'off', label: 'Hidden'),
                    (id: 'on', label: 'Show with others'),
                    (id: 'only', label: 'Hentai only'),
                  ])
                    AuroraChip(
                      label: mode.label,
                      selected: adultMode == mode.id,
                      onTap: () {
                        widget.onAdultMode!(mode.id);
                        setState(() => _limit = _pageSize);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _filter,
              onChanged: (_) => setState(() => _limit = _pageSize),
              style: context.texts.bodySmall?.copyWith(fontSize: 12.5),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: colors.bgSoft,
                hintText: 'Filter sources',
                hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 12),
                prefixIcon: Icon(Icons.filter_list_rounded, size: 16, color: colors.mutedDim),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: colors.line)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: colors.line)),
              ),
            ),
            const SizedBox(height: 8),
            if (_loading)
              Text('Loading sources…', style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5))
            else if (_error)
              Row(
                children: [
                  Expanded(child: Text('Could not load sources.', style: context.texts.bodySmall?.copyWith(color: colors.danger, fontSize: 11.5))),
                  TextButton(onPressed: _load, child: const Text('Retry')),
                ],
              )
            else if (sources != null && visible.isEmpty)
              Text('No matching sources.', style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
            if (playableNames.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final name in playableNames)
                    AuroraChip(
                      label: widget.collapseListings ? name : '$name · Open in PRAHA',
                      onTap: widget.readers[name],
                    ),
                ],
              ),
            if (listingNames.isNotEmpty) ...[
              const SizedBox(height: 8),
              if (widget.collapseListings)
                Text('Catalog-only sources (${listingNames.length})', style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5))
              else
                Text('Catalog entries pending reader integration', style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final name in listingNames.take(_limit))
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: colors.surfaceHigh.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: colors.line),
                      ),
                      child: Text(name, style: context.texts.labelSmall?.copyWith(fontSize: 10.5, color: colors.muted)),
                    ),
                ],
              ),
              if (_limit < listingNames.length)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: GradientButton(
                    label: 'Show more sources',
                    height: 36,
                    muted: true,
                    onTap: () => setState(() => _limit += _pageSize),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
