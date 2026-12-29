import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/books_extra_service.dart';
import '../services/network_tools_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';

/// Book sites: Anna's Archive, its WeLib mirror, Z-Library, OceanofPDF,
/// Comics-All and GetComics. Listings that sit behind a browser check open in
/// the browser; the rest list their files for the in-app reader.
class BookSitesScreen extends StatefulWidget {
  const BookSitesScreen({super.key});

  @override
  State<BookSitesScreen> createState() => _BookSitesScreenState();
}

class _BookSitesScreenState extends State<BookSitesScreen> {
  final TextEditingController _query = TextEditingController();
  Map<String, BookSite> _sites = const {};
  String? _source;
  bool _books = true;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  BookSitePage? _page;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final sites = await BooksExtraService.sites();
    if (!mounted) return;
    setState(() {
      _sites = sites;
      _source = sites.keys.contains('annasarchive') ? 'annasarchive' : (sites.isEmpty ? null : sites.keys.first);
      _loading = false;
    });
  }

  Future<void> _openUrl(String url) async {
    if (Platform.isAndroid) {
      final opened = await NetworkToolsService.openProtectedEmbed(url);
      if (opened) return;
    }
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _openFile(String url) async {
    if (Platform.isAndroid) {
      final opened = await NetworkToolsService.openReaderFile(url);
      if (opened) return;
    }
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _search() async {
    final source = _source;
    if (source == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _page = null;
    });
    try {
      final page = await BooksExtraService.search(source, _query.text.trim(), page: 1, books: _books);
      if (!mounted) return;
      setState(() {
        _page = page;
        _busy = false;
        if (page.items.isEmpty) _error = 'No titles returned by ${_sites[source]?.label ?? source}.';
      });
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      setState(() {
        _busy = false;
        _error = message;
      });
    }
  }

  Future<void> _openListing(BookSiteTitle title) async {
    final source = _source;
    if (source == null) return;
    final url = title.sourceUrl ?? '';
    if (url.isEmpty) return;
    final site = _sites[source];
    if (site?.browser == true) {
      await _openUrl(url);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final files = await BooksExtraService.files(source, url);
      if (!mounted) return;
      setState(() => _busy = false);
      if (files.isEmpty) {
        await _openUrl(url);
        return;
      }
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (sheetContext) {
          final colors = sheetContext.praha;
          return Container(
            decoration: BoxDecoration(color: colors.surfaceHigh, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
            padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.paddingOf(sheetContext).bottom + 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: sheetContext.texts.titleMedium),
                const SizedBox(height: 10),
                for (final file in files)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      radius: 14,
                      onTap: () {
                        Navigator.of(sheetContext).maybePop();
                        _openFile(file.url);
                      },
                      child: Row(
                        children: [
                          Icon(Icons.file_open_rounded, size: 18, color: colors.accent),
                          const SizedBox(width: 10),
                          Expanded(child: Text(file.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: sheetContext.texts.bodySmall?.copyWith(fontSize: 12.5))),
                          MetaTag(label: file.format),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                GradientButton(
                  label: 'Open listing',
                  icon: Icons.open_in_new_rounded,
                  height: 40,
                  muted: true,
                  expand: true,
                  onTap: () {
                    Navigator.of(sheetContext).maybePop();
                    _openUrl(url);
                  },
                ),
              ],
            ),
          );
        },
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _openSiteListing() async {
    final source = _source;
    if (source == null) return;
    final url = await BooksExtraService.siteUrl(source, _query.text.trim(), page: 1, books: _books);
    if (url.isEmpty) return;
    await _openUrl(url);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final source = _source;
    final site = source == null ? null : _sites[source];
    final page = _page;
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
                        Text('Book sites', style: context.texts.headlineMedium?.copyWith(fontSize: 23)),
                        Text(
                          'Anna’s Archive · WeLib · Z-Library · OceanofPDF · Comics-All · GetComics',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)))
            else ...[
              SizedBox(
                height: 46,
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                  scrollDirection: Axis.horizontal,
                  itemCount: _sites.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final entry = _sites.values.elementAt(index);
                    return AuroraChip(
                      label: entry.label,
                      selected: entry.id == _source,
                      onTap: () => setState(() {
                        _source = entry.id;
                        _page = null;
                        _error = null;
                      }),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                child: Row(
                  children: [
                    AuroraChip(label: 'Books', selected: _books, onTap: () => setState(() => _books = true)),
                    const SizedBox(width: 8),
                    AuroraChip(label: 'Comics', selected: !_books, onTap: () => setState(() => _books = false)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                child: GlassCard(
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
                            hintText: 'Search ${site?.label ?? 'this site'}',
                            hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 12.5),
                          ),
                        ),
                      ),
                      if (_busy)
                        const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      else
                        TextButton(onPressed: _search, child: const Text('Search')),
                    ],
                  ),
                ),
              ),
              if (site?.browser == true)
                Padding(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${site!.label} answers a browser check, so its listings open in the browser.',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5),
                        ),
                      ),
                      TextButton(onPressed: _openSiteListing, child: const Text('Open listing')),
                    ],
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                  child: Row(
                    children: [
                      Expanded(child: Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger, fontSize: 12))),
                      TextButton(onPressed: _openSiteListing, child: const Text('Open in browser')),
                    ],
                  ),
                ),
              Expanded(
                child: page == null || page.items.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 26, PrahaSpace.pageH, 30),
                        children: [
                          if (page == null && _error == null)
                            Text(
                              'Search a site above, or open its listing in the browser.',
                              style: context.texts.bodySmall?.copyWith(color: colors.mutedDim),
                            ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 30),
                        itemCount: page.items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final title = page.items[index];
                          return GlassCard(
                            padding: const EdgeInsets.all(10),
                            radius: 18,
                            onTap: () => _openListing(title),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: 56,
                                    height: 82,
                                    child: RemoteImage(url: title.poster ?? '', fallbackIcon: Icons.menu_book_rounded),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(title.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.2)),
                                      if ((title.summary ?? '').isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(title.summary!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11)),
                                      ],
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        children: [
                                          MetaTag(label: site?.label ?? 'Site'),
                                          if (site?.browser == true) const MetaTag(label: 'Opens in browser'),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Pressable(
                                    onTap: () => _openListing(title),
                                    child: Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
