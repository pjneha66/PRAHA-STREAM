import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/reading_extras.dart';
import '../theme/praha_theme.dart';

/// A chapter's paragraphs on a calm page, remembering where the reader
/// stopped inside the chapter: one paragraph per (novel, chapter), restored
/// after the text is in and saved on scroll, throttled to a second.
class ParagraphReaderView extends StatefulWidget {
  const ParagraphReaderView({
    super.key,
    required this.novelKey,
    required this.chapterKey,
    required this.paragraphs,
    this.fontSize = 17,
    this.dense = false,
    this.footer,
    this.levels = const [],
  });

  final String novelKey;
  final String chapterKey;
  final List<String> paragraphs;
  final double fontSize;
  final bool dense;
  final Widget? footer;

  /// Optional block levels (0 = paragraph, 1..3 = heading) when the source
  /// keeps headings.
  final List<int> levels;

  @override
  State<ParagraphReaderView> createState() => _ParagraphReaderViewState();
}

class _ParagraphReaderViewState extends State<ParagraphReaderView> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();
  final List<GlobalKey> _keys = [];
  Timer? _saveTimer;
  bool _positionLoaded = false;
  bool _userScrolled = false;
  int _lastSaved = -1;

  @override
  void initState() {
    super.initState();
    _syncKeys();
    _scroll.addListener(_onScroll);
    _restorePosition();
  }

  @override
  void didUpdateWidget(covariant ParagraphReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paragraphs.length != widget.paragraphs.length ||
        oldWidget.chapterKey != widget.chapterKey) {
      _syncKeys();
      _positionLoaded = false;
      _userScrolled = false;
      _lastSaved = -1;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _restorePosition();
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _syncKeys() {
    while (_keys.length < widget.paragraphs.length) {
      _keys.add(GlobalKey());
    }
    while (_keys.length > widget.paragraphs.length) {
      _keys.removeLast();
    }
  }

  Future<void> _restorePosition() async {
    final paragraph = await NovelPositionService.read(widget.novelKey, widget.chapterKey);
    if (!mounted || widget.paragraphs.isEmpty) return;
    _positionLoaded = true;
    if (paragraph <= 0 || paragraph >= widget.paragraphs.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // A paragraph near the end may need the list to lay out first.
      for (var attempt = 0; attempt < 3; attempt++) {
        final target = _keys[paragraph].currentContext;
        if (target != null && target.mounted) {
          await Scrollable.ensureVisible(target, alignment: 0.0, duration: Duration.zero);
          return;
        }
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
      }
    });
  }

  void _onScroll() {
    if (!_positionLoaded || !_userScrolled || widget.paragraphs.isEmpty) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 1), _savePosition);
  }

  void _savePosition() {
    if (!mounted) return;
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.attached) return;
    final top = 24.0;
    var paragraph = 0;
    for (var i = 0; i < _keys.length; i++) {
      final box = _keys[i].currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      final dy = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (dy <= top) paragraph = i;
    }
    if (paragraph == _lastSaved) return;
    _lastSaved = paragraph;
    NovelPositionService.save(widget.novelKey, widget.chapterKey, paragraph);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final fontSize = widget.fontSize;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification && notification.dragDetails != null) {
          _userScrolled = true;
        }
        if (notification is ScrollUpdateNotification && notification.dragDetails != null) {
          _userScrolled = true;
        }
        if (notification is ScrollEndNotification && _userScrolled) {
          _saveTimer?.cancel();
          _saveTimer = Timer(const Duration(seconds: 1), _savePosition);
        }
        return false;
      },
      child: SingleChildScrollView(
        key: _viewportKey,
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(22, widget.dense ? 8 : 22, 22, 36),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < widget.paragraphs.length; i++)
              Builder(builder: (context) {
                final level = i < widget.levels.length ? widget.levels[i] : 0;
                if (level > 0) {
                  final size = fontSize + (level == 1 ? 7 : level == 2 ? 4 : 2);
                  return Padding(
                    key: _keys[i],
                    padding: const EdgeInsets.only(top: 18, bottom: 8),
                    child: Text(
                      widget.paragraphs[i],
                      style: context.texts.titleLarge?.copyWith(fontSize: size, height: 1.3, fontWeight: FontWeight.w800),
                    ),
                  );
                }
                return Padding(
                  key: _keys[i],
                  padding: EdgeInsets.only(bottom: widget.dense ? 12 : 16),
                  child: Text(
                    widget.paragraphs[i],
                    style: context.texts.bodyLarge?.copyWith(
                      fontSize: fontSize,
                      height: 1.62,
                      color: colors.text.withValues(alpha: 0.92),
                    ),
                  ),
                );
              }),
            ?widget.footer,
          ],
        ),
      ),
    );
  }
}
