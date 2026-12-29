import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../navigation.dart';
import '../services/archive_service.dart';
import '../services/epub_service.dart';
import '../services/network_tools_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import 'epub_library_screen.dart';

/// Books & comics from the Internet Archive and Open Library — port of
/// archiveService.ts and comicBookSites.ts' archive side. EPUB files import
/// straight into the on-device EPUB library; other formats open in the browser.
class ArchiveReadingScreen extends StatefulWidget {
  const ArchiveReadingScreen({super.key});

  @override
  State<ArchiveReadingScreen> createState() => _ArchiveReadingScreenState();
}

class _ArchiveReadingScreenState extends State<ArchiveReadingScreen> {
  final ArchiveService _service = ArchiveService();
  final TextEditingController _search = TextEditingController();
  String _mode = 'archive';
  ArchiveCollection _collection = archiveCollections().first;
  List<ArchiveBook> _books = const [];
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _service.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _run([String? value]) async {
    final query = (value ?? _search.text).trim();
    if (_mode == 'openlibrary' && query.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _searched = true;
      _books = const [];
    });
    try {
      final books = _mode == 'openlibrary'
          ? await _service.searchOpenLibrary(query)
          : await _service.searchArchive(query, _collection);
      if (!mounted) return;
      setState(() {
        _books = books;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ArchiveException ? error.message : 'The archive could not be reached.';
      });
    }
  }

  Future<void> _pickCollection() async {
    final picked = await showModalBottomSheet<ArchiveCollection>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 20),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text('Collections', style: context.texts.titleMedium),
            ),
            for (final collection in archiveCollections())
              ListTile(
                dense: true,
                title: Text(collection.name, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                trailing: collection.id == _collection.id ? Icon(Icons.check_rounded, color: context.praha.accent) : null,
                onTap: () => Navigator.of(context).pop(collection),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _collection = picked);
    if (_searched) _run();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Archive', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text('Internet Archive & Open Library', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  AuroraChip(label: 'Internet Archive', selected: _mode == 'archive', onTap: () => setState(() => _mode = 'archive')),
                  const SizedBox(width: 8),
                  AuroraChip(label: 'Open Library', selected: _mode == 'openlibrary', onTap: () => setState(() => _mode = 'openlibrary')),
                ],
              ),
            ),
            if (_mode == 'archive')
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Pressable(
                    onTap: _pickCollection,
                    child: Text('Collection: ${_collection.name} ▾', style: context.texts.bodySmall?.copyWith(color: colors.accent, fontSize: 12)),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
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
                        onSubmitted: _run,
                        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: _mode == 'archive' ? 'Search archive.org texts' : 'Search Open Library',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                        ),
                      ),
                    ),
                    IconButton(icon: Icon(Icons.arrow_forward_rounded, size: 19, color: colors.accent), onPressed: _run),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _error != null
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 26, PrahaSpace.pageH, 30),
                          children: [
                            EmptyState(
                              icon: Icons.cloud_off_rounded,
                              title: 'Archive unreachable',
                              message: _error!,
                              action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _run),
                            ),
                          ],
                        )
                      : !_searched
                          ? ListView(
                              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 30),
                              children: const [
                                EmptyState(
                                  icon: Icons.auto_stories_rounded,
                                  title: 'Search the archive',
                                  message: 'Millions of free texts, comics and manga — search a collection above.',
                                ),
                              ],
                            )
                          : _books.isEmpty
                              ? ListView(
                                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 30),
                                  children: const [
                                    EmptyState(icon: Icons.search_off_rounded, title: 'No results', message: 'The archive listed nothing for that search.'),
                                  ],
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 32),
                                  itemCount: _books.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                                  itemBuilder: (context, index) {
                                    final book = _books[index];
                                    return GlassCard(
                                      padding: const EdgeInsets.all(10),
                                      radius: 18,
                                      onTap: () => Navigator.of(context).push(prahaRoute(ArchiveBookScreen(book: book))),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          RemoteImage(
                                            url: book.coverUrl ?? '',
                                            width: 54,
                                            height: 78,
                                            radius: BorderRadius.circular(9),
                                            fallbackIcon: Icons.menu_book_rounded,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                                                const SizedBox(height: 3),
                                                Text(
                                                  [book.authors.join(', '), if (book.year != null) book.year!].where((part) => part.isNotEmpty).join(' · '),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5),
                                                ),
                                                if (book.restricted) ...[
                                                  const SizedBox(height: 4),
                                                  const MetaTag(label: 'Lending · restricted'),
                                                ],
                                              ],
                                            ),
                                          ),
                                          Icon(Icons.chevron_right_rounded, color: colors.muted),
                                        ],
                                      ),
                                    );
                                  },
                                ),
            ),
          ],
        ),
      ),
    );
  }
}

class ArchiveBookScreen extends StatefulWidget {
  const ArchiveBookScreen({super.key, required this.book});
  final ArchiveBook book;

  @override
  State<ArchiveBookScreen> createState() => _ArchiveBookScreenState();
}

class _ArchiveBookScreenState extends State<ArchiveBookScreen> {
  final ArchiveService _service = ArchiveService();
  List<ArchiveBookFile> _files = const [];
  bool _loading = false;
  String? _error;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    final identifier = widget.book.identifier;
    if (identifier != null && identifier.isNotEmpty) {
      _loadFiles();
    }
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _loadFiles() async {
    final identifier = widget.book.identifier;
    if (identifier == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final files = await _service.itemFiles(identifier);
      if (!mounted) return;
      setState(() {
        _files = files;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ArchiveException ? error.message : 'The item metadata could not be loaded.';
      });
    }
  }

  Future<void> _openFile(ArchiveBookFile file) async {
    if (file.format == 'EPUB') {
      await _importEpub(file);
      return;
    }
    await launchUrl(Uri.parse(file.url), mode: LaunchMode.externalApplication);
  }

  Future<void> _importEpub(ArchiveBookFile file) async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final response = await http.get(Uri.parse(file.url)).timeout(const Duration(seconds: 60));
      if (response.statusCode < 200 || response.statusCode >= 300) throw EpubException('The download answered HTTP ${response.statusCode}.');
      final service = EpubService();
      final book = await service.importBytes(response.bodyBytes, fallbackName: file.name);
      if (!mounted) return;
      setState(() => _importing = false);
      await Navigator.of(context).push(prahaRoute(EpubDetailScreen(book: book, service: service)));
    } catch (error) {
      if (!mounted) return;
      setState(() => _importing = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error is EpubException ? error.message : 'That EPUB could not be downloaded.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final book = widget.book;
    final identifier = book.identifier;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(child: Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 18))),
                  if (identifier != null)
                    GlassIconButton(
                      icon: Icons.shield_rounded,
                      tooltip: 'Protected reader',
                      onTap: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final opened = await NetworkToolsService.openArchiveLoan(ArchiveService.detailsUrl(identifier));
                        if (!opened) {
                          messenger.showSnackBar(
                            const SnackBar(content: Text('The protected archive reader is available on Android.')),
                          );
                        }
                      },
                    ),
                  if (identifier != null)
                    GlassIconButton(
                      icon: Icons.open_in_new_rounded,
                      tooltip: 'Open on archive.org',
                      onTap: () => launchUrl(Uri.parse(ArchiveService.detailsUrl(identifier)), mode: LaunchMode.externalApplication),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 30),
                children: [
                  GlassCard(
                    padding: const EdgeInsets.all(16),
                    radius: 22,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RemoteImage(url: book.coverUrl ?? '', width: 96, height: 138, radius: BorderRadius.circular(12), fallbackIcon: Icons.menu_book_rounded),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(book.title, style: context.texts.titleMedium),
                              const SizedBox(height: 6),
                              Text(book.authors.isEmpty ? 'Unknown author' : book.authors.join(', '), style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                              const SizedBox(height: 8),
                              Wrap(spacing: 6, runSpacing: 6, children: [
                                MetaTag(label: book.source == 'archive' ? 'archive.org' : 'Open Library'),
                                if (book.year != null) MetaTag(label: book.year!),
                                if (book.restricted) const MetaTag(label: 'Lending · restricted'),
                              ]),
                              if (book.note != null) ...[
                                const SizedBox(height: 8),
                                Text(book.note!, style: context.texts.bodySmall?.copyWith(color: colors.success, fontSize: 11.5)),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (identifier == null)
                    GlassCard(
                      padding: const EdgeInsets.all(16),
                      radius: 20,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('No archive.org copy', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                          const SizedBox(height: 6),
                          Text('This edition has no full-text copy on archive.org. Open its Open Library page for availability.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                          const SizedBox(height: 12),
                          GradientButton(
                            label: 'Open on Open Library',
                            icon: Icons.open_in_new_rounded,
                            height: 42,
                            onTap: () => launchUrl(
                              Uri.parse(ArchiveService.workUrl(book.openLibraryKey ?? '')),
                              mode: LaunchMode.externalApplication,
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 30),
                      child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
                    )
                  else if (_error != null)
                    EmptyState(icon: Icons.cloud_off_rounded, title: 'Could not load files', message: _error!, action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _loadFiles))
                  else if (_files.isEmpty)
                    const EmptyState(icon: Icons.folder_off_rounded, title: 'No files', message: 'This item has no downloadable PDF, EPUB or CBZ files.')
                  else ...[
                    Text('Files · ${_files.length}', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                    const SizedBox(height: 8),
                    for (final file in _files) ...[
                      GlassCard(
                        padding: const EdgeInsets.all(12),
                        radius: 16,
                        onTap: () => _openFile(file),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: colors.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(7)),
                              child: Text(file.format, style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 10, fontWeight: FontWeight.w800)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(file.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(fontSize: 12))),
                            const SizedBox(width: 8),
                            Text(
                              file.format == 'EPUB' && _importing ? 'Importing…' : (ArchiveService.formatSize(file.sizeBytes).isNotEmpty ? ArchiveService.formatSize(file.sizeBytes) : (file.format == 'EPUB' ? 'Import' : 'Open')),
                              style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
