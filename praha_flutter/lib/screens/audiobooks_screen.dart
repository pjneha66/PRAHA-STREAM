import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../navigation.dart';
import '../services/audiobook_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'audiobook_detail_screen.dart';

/// Audiobooks — LibriVox's free public-domain audiobooks: latest list when the
/// search box is empty, title and author search otherwise.
class AudiobooksScreen extends StatefulWidget {
  const AudiobooksScreen({super.key});

  @override
  State<AudiobooksScreen> createState() => _AudiobooksScreenState();
}

class _AudiobooksScreenState extends State<AudiobooksScreen> {
  final AudiobookService _service = AudiobookService();
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  List<Audiobook> _books = const [];
  bool _loading = true;
  String? _error;
  String _query = '';
  int _token = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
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
      final books = await _service.search(_query);
      if (!mounted || token != _token) return;
      setState(() {
        _books = books;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _error = error is AudiobookException ? error.message : 'LibriVox could not be loaded.';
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

  void _open(Audiobook book) {
    Navigator.of(context).push(prahaRoute(AudiobookDetailScreen(book: book)));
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
                        Text('Audiobooks', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text('LibriVox · free public-domain audiobooks', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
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
                          hintText: 'Search by title or author',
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
            const SizedBox(height: 8),
            Expanded(child: _buildBody(colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PrahaColors colors) {
    if (_loading && _books.isEmpty) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
        itemCount: 6,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const ShimmerBox(height: 92, radius: 20),
      );
    }
    if (_error != null && _books.isEmpty) {
      return EmptyState(
        icon: Icons.headphones_rounded,
        title: 'Audiobooks couldn’t load',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
      );
    }
    if (_books.isEmpty) {
      return EmptyState(
        icon: Icons.headphones_rounded,
        title: _query.isEmpty ? 'No audiobooks here' : 'No audiobooks match “$_query”',
        message: _query.isEmpty ? 'Pull the list again in a moment.' : 'LibriVox searches whole titles and authors — try the full title or surname.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 34),
      itemCount: _books.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final book = _books[index];
        return Reveal(
          index: index > 10 ? 10 : index,
          offsetY: 10,
          child: GlassCard(
            padding: const EdgeInsets.all(12),
            radius: 20,
            onTap: () => _open(book),
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(
                      colors: [colors.accent.withValues(alpha: 0.22), colors.accentAlt.withValues(alpha: 0.1)],
                    ),
                    border: Border.all(color: colors.accent.withValues(alpha: 0.3)),
                  ),
                  child: Icon(Icons.headphones_rounded, color: colors.accent, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.4, height: 1.25)),
                      const SizedBox(height: 3),
                      Text(book.authorsLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          if (book.totalLabel.isNotEmpty) MetaTag(label: book.totalLabel),
                          if (book.sectionCount > 0) MetaTag(label: '${book.sectionCount} chapters'),
                          if (book.language.isNotEmpty) MetaTag(label: book.language),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
              ],
            ),
          ),
        );
      },
    );
  }
}
