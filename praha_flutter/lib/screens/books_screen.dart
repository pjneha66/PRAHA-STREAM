import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../navigation.dart';
import '../services/books_extra_service.dart';
import '../services/books_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'book_reader_screen.dart';

/// Books — Project Gutenberg's catalog through Gutendex and Bookracy's ebook
/// catalog: popular classics or curated categories when the search box is
/// empty, title/author search otherwise, and a built-in reader for the
/// plain-text editions.
class BooksScreen extends StatefulWidget {
  const BooksScreen({super.key});

  @override
  State<BooksScreen> createState() => _BooksScreenState();
}

class _BooksScreenState extends State<BooksScreen> {
  final BooksService _service = BooksService();
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  List<BookResult> _books = const [];
  List<BookracySection> _bookracy = const [];
  bool _loading = true;
  String? _error;
  String _query = '';
  String _source = 'gutenberg';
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
      if (_source == 'bookracy') {
        final sections = _query.isEmpty
            ? await BooksExtraService.bookracyFeatured()
            : [BookracySection('Results', await BooksExtraService.bookracySearch(_query))];
        if (!mounted || token != _token) return;
        setState(() {
          _bookracy = sections.where((section) => section.items.isNotEmpty).toList();
          _loading = false;
        });
        return;
      }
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
        _error = error is BooksException
            ? error.message
            : error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  void _setSource(String source) {
    if (_source == source) return;
    setState(() {
      _source = source;
      _books = const [];
      _bookracy = const [];
    });
    _load();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 420), () {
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

  Future<void> _open(BookResult book) async {
    if ((book.textUrl ?? '').isNotEmpty) {
      Navigator.of(context).push(prahaRoute(BookReaderScreen(book: book)));
      return;
    }
    if ((book.htmlUrl ?? '').isNotEmpty) {
      await launchUrl(Uri.parse(book.htmlUrl!), mode: LaunchMode.externalApplication);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('This edition has no readable copy listed.')),
    );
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
                        Text('Books', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text('Project Gutenberg · public domain, free to read', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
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
                          hintText: 'Search books or authors',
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
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  AuroraChip(label: 'Gutenberg', selected: _source == 'gutenberg', onTap: () => _setSource('gutenberg')),
                  const SizedBox(width: 8),
                  AuroraChip(label: 'Bookracy', selected: _source == 'bookracy', onTap: () => _setSource('bookracy')),
                  const Spacer(),
                  Text(
                    _source == 'bookracy' ? 'Direct downloads' : 'Public domain',
                    style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: _buildBody(context, colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, PrahaColors colors) {
    if (_source == 'bookracy') return _buildBookracy(context, colors);
    if (_loading && _books.isEmpty) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
        itemCount: 6,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const ShimmerBox(height: 108, radius: 20),
      );
    }
    if (_error != null && _books.isEmpty) {
      return EmptyState(
        icon: Icons.menu_book_rounded,
        title: 'Books couldn’t load',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
      );
    }
    if (_books.isEmpty) {
      return EmptyState(
        icon: Icons.menu_book_rounded,
        title: _query.isEmpty ? 'No books here yet' : 'No books match “$_query”',
        message: _query.isEmpty ? 'Pull the classics again in a moment.' : 'Try another title or the author’s name.',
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
            padding: const EdgeInsets.all(10),
            radius: 20,
            onTap: () => _open(book),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 62,
                    height: 92,
                    child: RemoteImage(url: book.coverUrl ?? '', fallbackIcon: Icons.menu_book_rounded),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.4, height: 1.25)),
                      const SizedBox(height: 3),
                      Text(book.authorsLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          if ((book.textUrl ?? '').isNotEmpty) const _ReadBadge(label: 'Read here'),
                          MetaTag(label: '${book.downloads} downloads'),
                          if (book.language != 'en') MetaTag(label: book.language.toUpperCase()),
                        ],
                      ),
                      if (book.subjects.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          book.subjects.take(2).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.4),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Pressable(
                    onTap: () => _open(book),
                    child: Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

extension _BookracyBody on _BooksScreenState {
  Widget _buildBookracy(BuildContext context, PrahaColors colors) {
    if (_loading && _bookracy.isEmpty) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
        itemCount: 6,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const ShimmerBox(height: 108, radius: 20),
      );
    }
    if (_error != null && _bookracy.isEmpty) {
      return EmptyState(
        icon: Icons.menu_book_rounded,
        title: 'Bookracy couldn’t load',
        message: _error!,
        action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
      );
    }
    if (_bookracy.isEmpty) {
      return EmptyState(
        icon: Icons.menu_book_rounded,
        title: _query.isEmpty ? 'No books here yet' : 'No books match “$_query”',
        message: 'Bookracy is unavailable. Search the other catalogs or retry.',
      );
    }
    final rows = <Widget>[];
    for (final section in _bookracy) {
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 8),
        child: Text(section.label, style: context.texts.titleMedium?.copyWith(fontSize: 15)),
      ));
      for (final book in section.items) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 0, PrahaSpace.pageH, 10),
          child: GlassCard(
            padding: const EdgeInsets.all(10),
            radius: 20,
            onTap: () async {
              final url = book.downloadUrl;
              if (url == null || url.isEmpty) return;
              await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
            },
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 62,
                    height: 92,
                    child: RemoteImage(url: book.coverUrl ?? '', fallbackIcon: Icons.menu_book_rounded),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.4, height: 1.25)),
                      const SizedBox(height: 3),
                      Text(book.authorsLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          MetaTag(label: book.format.toUpperCase()),
                          if (book.year != null && book.year!.isNotEmpty) MetaTag(label: book.year!),
                          if (book.size != null && book.size!.isNotEmpty) MetaTag(label: book.size!),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Pressable(
                    onTap: () async {
                      final url = book.downloadUrl;
                      if (url == null || url.isEmpty) return;
                      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                    },
                    child: Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
                  ),
                ),
              ],
            ),
          ),
        ));
      }
    }
    return ListView(children: [...rows, const SizedBox(height: 24)]);
  }
}

class _ReadBadge extends StatelessWidget {
  const _ReadBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: colors.accent.withValues(alpha: 0.35)),
      ),
      child: Text(label, style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 9.6, fontWeight: FontWeight.w800)),
    );
  }
}
