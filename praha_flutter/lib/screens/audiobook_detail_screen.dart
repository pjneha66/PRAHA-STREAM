import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/audiobook_service.dart';
import '../services/global_audio.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/reveal.dart';

/// One LibriVox audiobook: its chapters, with a chapter player that rolls on
/// to the next section when one ends.
class AudiobookDetailScreen extends StatefulWidget {
  const AudiobookDetailScreen({super.key, required this.book});

  final Audiobook book;

  @override
  State<AudiobookDetailScreen> createState() => _AudiobookDetailScreenState();
}

class _AudiobookDetailScreenState extends State<AudiobookDetailScreen> {
  AudioPlayer get _player => GlobalAudio.instance.player;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<void>? _completeSub;

  int _currentIndex = -1;
  bool _connecting = false;
  bool _playingAudio = false;
  String? _playError;
  bool _expanded = false;

  List<AudiobookSection> get _sections => widget.book.sections;

  AudiobookSection? get _current =>
      _currentIndex >= 0 && _currentIndex < _sections.length ? _sections[_currentIndex] : null;

  @override
  void initState() {
    super.initState();
    _stateSub = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _playingAudio = state == PlayerState.playing);
    });
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      if (_currentIndex + 1 < _sections.length) {
        _playAt(_currentIndex + 1);
      } else {
        setState(() => _playingAudio = false);
      }
    });
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _completeSub?.cancel();
    super.dispose();
  }

  Future<void> _playAt(int index) async {
    if (index < 0 || index >= _sections.length) return;
    final section = _sections[index];
    setState(() {
      _connecting = true;
      _playError = null;
      _currentIndex = index;
    });
    try {
      await GlobalAudio.instance.playUrl(
        section.listenUrl,
        title: widget.book.title,
        subtitle: section.title,
        artwork: null,
      );
      if (!mounted) return;
      setState(() => _connecting = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _playingAudio = false;
        _playError = 'Playback was refused for this chapter.';
      });
    }
  }

  Future<void> _togglePlayback() async {
    if (_currentIndex < 0) {
      if (_sections.isNotEmpty) await _playAt(0);
      return;
    }
    if (_playingAudio && !_connecting) {
      await _player.pause();
      if (mounted) setState(() => _playingAudio = false);
      return;
    }
    await _playAt(_currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final book = widget.book;
    final current = _current;

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(12, topInset > 0 ? 8 : 14, 12, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleMedium),
                  ),
                  if ((book.urlLibrivox ?? '').isNotEmpty)
                    GlassIconButton(
                      icon: Icons.open_in_new_rounded,
                      size: 38,
                      iconSize: 18,
                      tooltip: 'Open on LibriVox',
                      onTap: () => launchUrl(Uri.parse(book.urlLibrivox!), mode: LaunchMode.externalApplication),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, current != null ? 12 : 34),
                children: [
                  GlassCard(
                    padding: const EdgeInsets.all(16),
                    radius: 22,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 76,
                              height: 76,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                gradient: LinearGradient(colors: [colors.accent.withValues(alpha: 0.22), colors.accentAlt.withValues(alpha: 0.1)]),
                                border: Border.all(color: colors.accent.withValues(alpha: 0.3)),
                              ),
                              child: Icon(Icons.headphones_rounded, color: colors.accent, size: 32),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(book.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 18)),
                                  const SizedBox(height: 4),
                                  Text(book.authorsLabel, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      if (book.totalLabel.isNotEmpty) MetaTag(label: book.totalLabel),
                                      if (_sections.isNotEmpty) MetaTag(label: '${_sections.length} chapters'),
                                      if (book.language.isNotEmpty) MetaTag(label: book.language),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (book.description.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: Text(
                              book.description,
                              maxLines: _expanded ? null : 4,
                              overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                              style: context.texts.bodyMedium?.copyWith(height: 1.5, fontSize: 12.8),
                            ),
                          ),
                          if (book.description.length > 220)
                            GestureDetector(
                              onTap: () => setState(() => _expanded = !_expanded),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Text(
                                  _expanded ? 'Show less' : 'Read more',
                                  style: context.texts.labelMedium?.copyWith(color: colors.accent, fontSize: 12.5),
                                ),
                              ),
                            ),
                        ],
                        if (_sections.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          GradientButton(
                            label: current == null ? 'Play from chapter 1' : 'Play chapter ${current.number}',
                            icon: _playingAudio ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            expand: true,
                            onTap: _togglePlayback,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (_sections.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text('No chapters are listed for this audiobook.', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim)),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text('Chapters', style: context.texts.titleLarge?.copyWith(fontSize: 18)),
                    ),
                    for (var i = 0; i < _sections.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Reveal(
                          index: i > 8 ? 8 : i,
                          offsetY: 10,
                          child: _SectionTile(
                            section: _sections[i],
                            current: i == _currentIndex,
                            playing: i == _currentIndex && _playingAudio,
                            onTap: () => _playAt(i),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            if (current != null) _AudiobookMiniPlayer(
              section: current,
              connecting: _connecting,
              playing: _playingAudio,
              error: _playError,
              hasPrev: _currentIndex > 0,
              hasNext: _currentIndex + 1 < _sections.length,
              onToggle: _togglePlayback,
              onPrev: () => _playAt(_currentIndex - 1),
              onNext: () => _playAt(_currentIndex + 1),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTile extends StatelessWidget {
  const _SectionTile({required this.section, required this.current, required this.playing, required this.onTap});

  final AudiobookSection section;
  final bool current;
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      radius: 16,
      border: Border.all(color: current ? colors.accent.withValues(alpha: 0.5) : colors.line),
      onTap: onTap,
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '${section.number}',
              style: context.texts.labelMedium?.copyWith(color: current ? colors.accent : colors.mutedDim, fontSize: 11.5),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  section.title.isEmpty ? 'Chapter ${section.number}' : section.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.titleSmall?.copyWith(fontSize: 12.8, color: current ? colors.accent : colors.text),
                ),
                if (section.durationLabel.isNotEmpty)
                  Text(section.durationLabel, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10)),
              ],
            ),
          ),
          Icon(
            playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
            color: current ? colors.accent : colors.muted,
            size: 26,
          ),
        ],
      ),
    );
  }
}

class _AudiobookMiniPlayer extends StatelessWidget {
  const _AudiobookMiniPlayer({
    required this.section,
    required this.connecting,
    required this.playing,
    required this.error,
    required this.hasPrev,
    required this.hasNext,
    required this.onToggle,
    required this.onPrev,
    required this.onNext,
  });

  final AudiobookSection section;
  final bool connecting;
  final bool playing;
  final String? error;
  final bool hasPrev;
  final bool hasNext;
  final VoidCallback onToggle;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final status = connecting ? 'Connecting…' : (error ?? (playing ? 'Playing' : 'Paused'));
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(colors: [colors.surfaceHigh, colors.surface]),
            border: Border.all(color: colors.accent.withValues(alpha: 0.35)),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 28, offset: const Offset(0, 12)),
            ],
          ),
          child: Row(
            children: [
              Icon(Icons.headphones_rounded, color: colors.accent, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      section.title.isEmpty ? 'Chapter ${section.number}' : section.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.texts.titleSmall?.copyWith(fontSize: 12.8),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Chapter ${section.number} · $status',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.texts.labelSmall?.copyWith(color: error != null ? colors.danger : colors.accent, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              GlassIconButton(icon: Icons.skip_previous_rounded, size: 36, iconSize: 18, tooltip: 'Previous', onTap: hasPrev ? onPrev : null),
              const SizedBox(width: 4),
              if (connecting)
                const SizedBox(width: 34, height: 34, child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
              else
                GlassIconButton(
                  icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 40,
                  iconSize: 21,
                  accent: true,
                  tooltip: playing ? 'Pause' : 'Play',
                  onTap: onToggle,
                ),
              const SizedBox(width: 4),
              GlassIconButton(icon: Icons.skip_next_rounded, size: 36, iconSize: 18, tooltip: 'Next', onTap: hasNext ? onNext : null),
            ],
          ),
        ),
      ),
    );
  }
}
