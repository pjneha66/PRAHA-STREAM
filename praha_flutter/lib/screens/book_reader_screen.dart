import 'package:material_ui/material_ui.dart';

import '../services/books_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';

/// The plain-text book reader: chapters as paragraphs, adjustable text size,
/// and a dark page that keeps the aurora out of the way of reading.
class BookReaderScreen extends StatefulWidget {
  const BookReaderScreen({super.key, required this.book});

  final BookResult book;

  @override
  State<BookReaderScreen> createState() => _BookReaderScreenState();
}

class _BookReaderScreenState extends State<BookReaderScreen> {
  final BooksService _service = BooksService();
  List<String> _paragraphs = const [];
  bool _loading = true;
  String? _error;
  double _fontSize = 17;
  bool _showControls = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final text = await _service.fetchText(widget.book);
      final paragraphs = BooksService.paragraphs(text);
      if (!mounted) return;
      setState(() {
        _paragraphs = paragraphs;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is BooksException ? error.message : 'This book could not be opened.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: colors.bgSoft,
      body: Stack(
        children: [
          if (_loading)
            const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
          else if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: EmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: 'The book couldn’t open',
                  message: _error!,
                  action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
                ),
              ),
            )
          else
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => setState(() => _showControls = !_showControls),
              child: ListView.builder(
                padding: EdgeInsets.fromLTRB(22, topInset + 64, 22, bottomInset + 70),
                itemCount: _paragraphs.length,
                itemBuilder: (context, index) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      _paragraphs[index],
                      style: context.texts.bodyLarge?.copyWith(
                        fontSize: _fontSize,
                        height: 1.62,
                        color: colors.text.withValues(alpha: 0.92),
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  );
                },
              ),
            ),
          if (_loading || _error == null)
            IgnorePointer(
              ignoring: !_showControls,
              child: AnimatedOpacity(
                opacity: _showControls ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Column(
                  children: [
                    Container(
                      padding: EdgeInsets.fromLTRB(12, topInset + 6, 12, 22),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [colors.bg.withValues(alpha: 0.96), colors.bg.withValues(alpha: 0.0)],
                        ),
                      ),
                      child: Row(
                        children: [
                          GlassIconButton(icon: Icons.arrow_back_rounded, size: 40, iconSize: 19, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(widget.book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                                Text(widget.book.authorsLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
                              ],
                            ),
                          ),
                          GlassIconButton(
                            icon: Icons.text_decrease_rounded,
                            size: 38,
                            iconSize: 18,
                            tooltip: 'Smaller text',
                            onTap: _fontSize > 13 ? () => setState(() => _fontSize -= 1) : null,
                          ),
                          const SizedBox(width: 6),
                          GlassIconButton(
                            icon: Icons.text_increase_rounded,
                            size: 38,
                            iconSize: 18,
                            tooltip: 'Bigger text',
                            onTap: _fontSize < 26 ? () => setState(() => _fontSize += 1) : null,
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (!_loading && _error == null)
                      Container(
                        padding: EdgeInsets.fromLTRB(16, 18, 16, bottomInset + 10),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [colors.bg.withValues(alpha: 0.94), colors.bg.withValues(alpha: 0.0)],
                          ),
                        ),
                        child: Row(
                          children: [
                            Pressable(
                              onTap: _fontSize > 13 ? () => setState(() => _fontSize -= 1) : null,
                              child: Text('A−', style: context.texts.titleMedium?.copyWith(color: _fontSize > 13 ? colors.text : colors.mutedDim)),
                            ),
                            const Spacer(),
                            Text(
                              '${_paragraphs.length} paragraphs',
                              style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5),
                            ),
                            const Spacer(),
                            Pressable(
                              onTap: _fontSize < 26 ? () => setState(() => _fontSize += 1) : null,
                              child: Text('A+', style: context.texts.titleMedium?.copyWith(color: _fontSize < 26 ? colors.text : colors.mutedDim)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
