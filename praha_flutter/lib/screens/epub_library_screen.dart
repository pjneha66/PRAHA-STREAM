import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../services/epub_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';

/// Local EPUB shelf — port of services/localEpub.ts with a native file picker,
/// URL import, chapter list and a clean dark reader.
class EpubLibraryScreen extends StatefulWidget {
  const EpubLibraryScreen({super.key});

  @override
  State<EpubLibraryScreen> createState() => _EpubLibraryScreenState();
}

class _EpubLibraryScreenState extends State<EpubLibraryScreen> {
  final EpubService _service = EpubService();
  List<LocalEpubBook> _books = const [];
  bool _loading = true;
  bool _importing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final books = await _service.listBooks();
      if (!mounted) return;
      setState(() {
        _books = books;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _pickFile() async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['epub'], withData: false);
      final path = result?.files.single.path;
      if (path == null) {
        if (mounted) setState(() => _importing = false);
        return;
      }
      await _service.importFile(File(path));
      if (!mounted) return;
      setState(() => _importing = false);
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _error = error is EpubException ? error.message : 'That EPUB could not be imported.';
      });
    }
  }

  Future<void> _importUrl() async {
    if (_importing) return;
    final controller = TextEditingController();
    final url = await showDialog<String>(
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
                Text('Import EPUB from URL', style: context.texts.titleLarge),
                const SizedBox(height: 10),
                TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: TextInputType.url,
                  style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                  decoration: const InputDecoration(hintText: 'https://…/book.epub', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    GradientButton(label: 'Download', height: 40, onTap: () => Navigator.of(context).pop(controller.text)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    controller.dispose();
    final link = (url ?? '').trim();
    if (link.isEmpty) return;
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final response = await http.get(Uri.parse(link)).timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) throw EpubException('The download answered HTTP ${response.statusCode}.');
      final name = Uri.parse(link).pathSegments.isEmpty ? 'book.epub' : Uri.parse(link).pathSegments.last;
      await _service.importBytes(response.bodyBytes, fallbackName: name);
      if (!mounted) return;
      setState(() => _importing = false);
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _error = error is EpubException ? error.message : 'That EPUB could not be downloaded.';
      });
    }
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
                        Text('EPUB library', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text('Books kept on this device', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.link_rounded, tooltip: 'Import from URL', onTap: _importUrl),
                  const SizedBox(width: 6),
                  GlassIconButton(icon: Icons.add_rounded, tooltip: 'Add EPUB', accent: true, onTap: _pickFile),
                ],
              ),
            ),
            if (_importing) const LinearProgressIndicator(minHeight: 2),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                child: Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _books.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 30),
                          children: [
                            EmptyState(
                              icon: Icons.auto_stories_rounded,
                              title: 'No EPUB books yet',
                              message: 'Add an .epub file from this device or import one from a URL. It stays on this device.',
                              action: GradientButton(label: 'Add EPUB', icon: Icons.add_rounded, onTap: _pickFile),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
                          itemCount: _books.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final book = _books[index];
                            return GlassCard(
                              padding: const EdgeInsets.all(12),
                              radius: 18,
                              onTap: () async {
                                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EpubDetailScreen(book: book, service: _service)));
                                _load();
                              },
                              child: Row(
                                children: [
                                  Container(
                                    width: 46,
                                    height: 60,
                                    decoration: BoxDecoration(color: colors.surfaceHigh, borderRadius: BorderRadius.circular(10)),
                                    child: Icon(Icons.menu_book_rounded, color: colors.accent, size: 22),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                                        const SizedBox(height: 2),
                                        Text(
                                          [if (book.author != null && book.author!.isNotEmpty) book.author!, '${book.chapters.length} chapters'].join(' · '),
                                          style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(Icons.delete_outline_rounded, color: colors.muted, size: 20),
                                    onPressed: () async {
                                      await _service.removeBook(book.id);
                                      _load();
                                    },
                                  ),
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

class EpubDetailScreen extends StatelessWidget {
  const EpubDetailScreen({super.key, required this.book, required this.service});
  final LocalEpubBook book;
  final EpubService service;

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
                  Expanded(child: Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 18))),
                ],
              ),
            ),
            if ((book.description ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                child: Text(book.description!, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
              ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
                itemCount: book.chapters.length,
                separatorBuilder: (_, _) => Divider(color: colors.line, height: 1),
                itemBuilder: (context, index) => ListTile(
                  dense: true,
                  title: Text(book.chapters[index].label, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                  trailing: Icon(Icons.chevron_right_rounded, color: colors.muted),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => EpubReaderScreen(book: book, service: service, startIndex: index),
                  )),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EpubReaderScreen extends StatefulWidget {
  const EpubReaderScreen({super.key, required this.book, required this.service, this.startIndex = 0});
  final LocalEpubBook book;
  final EpubService service;
  final int startIndex;

  @override
  State<EpubReaderScreen> createState() => _EpubReaderScreenState();
}

class _EpubReaderScreenState extends State<EpubReaderScreen> {
  late int _index = widget.startIndex;
  List<String> _paragraphs = const [];
  bool _loading = true;
  String? _error;
  double _fontSize = 17;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final paragraphs = await widget.service.chapterParagraphs(widget.book, _index);
      if (!mounted) return;
      setState(() {
        _paragraphs = paragraphs;
        _loading = false;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is EpubException ? error.message : 'This chapter could not be read.';
      });
    }
  }

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.book.chapters.length) return;
    setState(() => _index = next);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final chapter = widget.book.chapters[_index];
    return Scaffold(
      backgroundColor: colors.bgSoft,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, size: 38, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11)),
                        Text(chapter.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.text_decrease_rounded, size: 36, onTap: () => setState(() => _fontSize = (_fontSize - 1).clamp(13, 26)), tooltip: 'Smaller text'),
                  const SizedBox(width: 4),
                  GlassIconButton(icon: Icons.text_increase_rounded, size: 36, onTap: () => setState(() => _fontSize = (_fontSize + 1).clamp(13, 26)), tooltip: 'Bigger text'),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: EmptyState(
                              icon: Icons.menu_book_rounded,
                              title: 'Could not read',
                              message: _error!,
                              action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _load),
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(22, 16, 22, 30),
                          itemCount: _paragraphs.length,
                          itemBuilder: (context, index) => Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Text(
                              _paragraphs[index],
                              style: context.texts.bodyLarge?.copyWith(fontSize: _fontSize, height: 1.6, color: colors.text),
                            ),
                          ),
                        ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: GradientButton(
                      label: 'Previous',
                      icon: Icons.chevron_left_rounded,
                      height: 40,
                      muted: true,
                      onTap: _index > 0 ? () => _go(-1) : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text('${_index + 1}/${widget.book.chapters.length}', style: context.texts.labelMedium),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GradientButton(
                      label: 'Next',
                      icon: Icons.chevron_right_rounded,
                      height: 40,
                      onTap: _index + 1 < widget.book.chapters.length ? () => _go(1) : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
