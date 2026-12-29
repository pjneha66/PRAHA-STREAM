import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../navigation.dart';
import '../services/app_state.dart';
import '../services/mpv_service.dart';
import '../services/network_tools_service.dart';
import '../services/playback_tuning.dart';
import '../services/player_extras.dart';
import '../services/ui_bridge.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import 'player_screen.dart';

const List<double> _mpvSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// The mpv playback screen: libmpv renders through a SurfaceView platform view
/// while this layer draws the glass controls. It follows the same queue as the
/// Media3 player — a source that fails or a film that ends moves to the next.
class MpvPlayerScreen extends StatefulWidget {
  const MpvPlayerScreen({super.key, required this.queue, this.initialIndex = 0});

  final List<PlaybackSource> queue;
  final int initialIndex;

  @override
  State<MpvPlayerScreen> createState() => _MpvPlayerScreenState();
}

class _MpvPlayerScreenState extends State<MpvPlayerScreen> {
  int _index = 0;
  MpvState _state = const MpvState();
  Timer? _poll;
  bool _initializing = true;
  bool _handlingError = false;
  String? _error;
  String? _notice;
  Timer? _noticeTimer;
  bool _showControls = true;
  Timer? _hideTimer;
  double _speed = 1.0;
  int _lastSavedSecond = -1;
  AppState? _app;

  PlaybackSource? get _source => widget.queue.isEmpty ? null : widget.queue[_index.clamp(0, widget.queue.length - 1)];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = context.read<AppState>();
  }

  @override
  void initState() {
    super.initState();
    _index = widget.queue.isEmpty ? 0 : widget.initialIndex.clamp(0, widget.queue.length - 1);
    _lockLandscape();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _hideTimer?.cancel();
    _noticeTimer?.cancel();
    _persistProgress();
    MpvService.stop();
    MpvService.release();
    _restoreSystemUi();
    super.dispose();
  }

  Future<void> _lockLandscape() async {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _restoreSystemUi() async {
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _start() async {
    if (widget.queue.isEmpty) {
      setState(() {
        _initializing = false;
        _error = 'No playable source was provided.';
      });
      return;
    }
    await MpvService.initialize();
    await PlaybackTuning.applyToMpv();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 300), (_) => _tick());
    await _loadCurrent();
  }

  Future<void> _loadCurrent() async {
    final source = _source;
    if (source == null) return;
    setState(() {
      _initializing = true;
      _error = null;
      _handlingError = false;
      _state = const MpvState();
      _lastSavedSecond = -1;
    });
    // Give the platform view a moment to create its surface before asking mpv
    // to open the stream, so the first frame has somewhere to render.
    await Future.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    var startSeconds = 0.0;
    final media = source.media;
    if (media != null) {
      final progress = _app?.progressFor(media);
      final resume = progress?.position ?? 0;
      if (resume > 5) startSeconds = resume;
    }
    try {
      await MpvService.setRate(_speed);
      await PlaybackTuning.applyToMpv();
      await PlaybackTuning.applyShaders();
      await MpvService.load(source.url, headers: source.headers, startSeconds: startSeconds);
    } catch (_) {
      _fail('mpv could not load this source.');
    }
  }

  void _tick() {
    MpvService.state().then((state) {
      if (!mounted) return;
      final previous = _state;
      if (state.error != null && !_handlingError) {
        _fail(state.error!);
        return;
      }
      if (state.loaded && !previous.loaded) {
        setState(() {
          _state = state;
          _initializing = false;
        });
        _scheduleHide();
        PlaybackTuning.applyRefreshRate();
        return;
      }
      if (state.ended && previous.ended == false) {
        setState(() => _state = state);
        _persistProgress();
        if (_index + 1 < widget.queue.length) {
          _index += 1;
          _showNotice('Next source ${_index + 1} of ${widget.queue.length}');
          _loadCurrent();
        } else {
          setState(() => _initializing = false);
        }
        return;
      }
      if (state.loaded || state.position > 0 || state.duration > 0) {
        setState(() => _state = state);
      }
      final second = state.position.floor();
      if (state.loaded && second != _lastSavedSecond && second % 4 == 0) {
        _lastSavedSecond = second;
        _persistProgress();
      }
    });
  }

  void _persistProgress() {
    final media = _source?.media;
    if (media == null) return;
    if (_state.duration <= 0) return;
    _app?.saveProgress(
      media,
      _state.position,
      _state.duration,
      episodeLabel: _source?.episodeLabel,
    );
  }

  void _fail(String message) {
    if (_handlingError) return;
    _handlingError = true;
    if (_index + 1 < widget.queue.length) {
      _index += 1;
      _showNotice('“${_source?.sourceName ?? 'Source'}” failed — trying source ${_index + 1} of ${widget.queue.length}');
      _loadCurrent();
    } else {
      setState(() {
        _initializing = false;
        _error = message;
      });
    }
  }

  void _showNotice(String message) {
    _noticeTimer?.cancel();
    setState(() => _notice = message);
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showControls = false);
    });
  }

  void _pulseControls() {
    setState(() => _showControls = true);
    _scheduleHide();
  }

  Future<void> _togglePlay() async {
    if (_state.paused) {
      await MpvService.play();
    } else {
      await MpvService.pause();
      _persistProgress();
    }
    _pulseControls();
  }

  Future<void> _seekBy(double seconds) async {
    await MpvService.seek(timeMs: (seconds * 1000).round(), relative: true);
    _pulseControls();
  }

  Future<void> _seekTo(double seconds) async {
    await MpvService.seek(timeMs: (seconds * 1000).round());
    _pulseControls();
  }

  Future<void> _cycleSpeed() async {
    final next = _mpvSpeeds[(_mpvSpeeds.indexOf(_speed) + 1) % _mpvSpeeds.length];
    setState(() => _speed = next);
    await MpvService.setRate(next);
    _showNotice('Speed ${next}x');
    _pulseControls();
  }

  Future<void> _openExternalPlayer() async {
    final source = _source;
    if (source == null) return;
    var url = source.url;
    if (source.headers.isNotEmpty) {
      final proxied = await NetworkToolsService.proxyStreamUrl(source.url, source.headers);
      if (proxied.isNotEmpty) url = proxied;
    }
    final opened = await UiBridge.openExternalPlayer(url, title: source.mediaTitle ?? '');
    if (!opened && mounted) _showNotice('No video player is installed.');
  }

  Future<void> _openMpvMenu() async {
    _hideTimer?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return _MpvExtrasSheet(
          onSeek: (seconds) {
            MpvService.seek(timeMs: (seconds * 1000).round());
            Navigator.of(sheetContext).pop();
            _pulseControls();
          },
        );
      },
    );
    _pulseControls();
  }

  void _switchToMedia3() {
    _poll?.cancel();
    _persistProgress();
    Navigator.of(context).pushReplacement(
      prahaRoute(PlayerScreen(queue: widget.queue, initialIndex: _index, forceMedia3: true)),
    );
  }

  String _format(double seconds) {
    final total = seconds < 0 ? 0 : seconds.round();
    final minutes = total ~/ 60;
    final rest = total % 60;
    return '$minutes:${rest.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final source = _source;
    final title = source?.mediaTitle ?? 'Now playing';
    final subtitle = source?.subtitle ?? source?.sourceName;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final duration = _state.duration;
    final position = _state.position.clamp(0.0, duration > 0 ? duration : 1.0).toDouble();

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const MpvView(),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_showControls) {
                setState(() => _showControls = false);
                _hideTimer?.cancel();
              } else {
                _pulseControls();
              }
            },
            onDoubleTapDown: (details) => _pulseControls(),
            onDoubleTap: () => _seekBy(10),
          ),
          if (_initializing && _error == null)
            Container(
              color: Colors.black.withValues(alpha: 0.55),
              child: const Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
            ),
          if (_error != null && !_initializing)
            Container(
              color: Colors.black.withValues(alpha: 0.82),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: GlassCard(
                    padding: const EdgeInsets.all(20),
                    radius: 24,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.error_outline_rounded, color: colors.danger, size: 32),
                        const SizedBox(height: 10),
                        Text('Playback stopped', style: context.texts.titleLarge),
                        const SizedBox(height: 6),
                        Text(_error!, textAlign: TextAlign.center, style: context.texts.bodyMedium),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            GradientButton(label: 'Retry', icon: Icons.refresh_rounded, height: 44, onTap: _loadCurrent),
                            const SizedBox(width: 10),
                            GradientButton(label: 'Media3', muted: true, height: 44, onTap: _switchToMedia3),
                            const SizedBox(width: 10),
                            GradientButton(label: 'Back', muted: true, height: 44, onTap: () => Navigator.of(context).maybePop()),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_notice != null)
            Positioned(
              top: topInset + 66,
              left: 20,
              right: 20,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    child: Text(_notice!, style: context.texts.labelMedium?.copyWith(color: Colors.white, fontSize: 11.5)),
                  ),
                ),
              ),
            ),
          IgnorePointer(
            ignoring: !_showControls,
            child: AnimatedOpacity(
              opacity: _showControls ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              child: Column(
                children: [
                  Container(
                    padding: EdgeInsets.fromLTRB(12, topInset + 8, 12, 28),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black.withValues(alpha: 0.78), Colors.transparent],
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
                              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleMedium),
                              if (subtitle != null && subtitle.isNotEmpty)
                                Text(
                                  '$subtitle · mpv',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.texts.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.65)),
                                ),
                            ],
                          ),
                        ),
                        if (widget.queue.length > 1) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                            ),
                            child: Text(
                              'Source ${_index + 1}/${widget.queue.length}',
                              style: context.texts.labelSmall?.copyWith(color: Colors.white, fontSize: 10.5),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        GlassIconButton(
                          icon: Icons.tune_rounded,
                          size: 40,
                          iconSize: 19,
                          tooltip: 'Tracks, chapters & sync',
                          onTap: _openMpvMenu,
                        ),
                        const SizedBox(width: 8),
                        GlassIconButton(
                          icon: Icons.open_in_new_rounded,
                          size: 40,
                          iconSize: 19,
                          tooltip: 'Open in another player',
                          onTap: _openExternalPlayer,
                        ),
                        const SizedBox(width: 8),
                        GlassIconButton(
                          icon: Icons.video_settings_rounded,
                          size: 40,
                          iconSize: 19,
                          tooltip: 'Use Media3',
                          onTap: _switchToMedia3,
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      GlassIconButton(icon: Icons.replay_10_rounded, size: 54, iconSize: 26, tooltip: 'Back 10s', onTap: () => _seekBy(-10)),
                      const SizedBox(width: 26),
                      Pressable(
                        onTap: _togglePlay,
                        child: Container(
                          width: 70,
                          height: 70,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(colors: [colors.accent, colors.accentAlt]),
                            boxShadow: [BoxShadow(color: colors.accent.withValues(alpha: 0.45), blurRadius: 28)],
                          ),
                          child: Icon(
                            _state.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                            color: colors.bg,
                            size: 36,
                          ),
                        ),
                      ),
                      const SizedBox(width: 26),
                      GlassIconButton(icon: Icons.forward_10_rounded, size: 54, iconSize: 26, tooltip: 'Forward 10s', onTap: () => _seekBy(10)),
                    ],
                  ),
                  const Spacer(),
                  Container(
                    padding: EdgeInsets.fromLTRB(16, 26, 16, bottomInset + 12),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Colors.black.withValues(alpha: 0.86), Colors.transparent],
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(_format(position), style: context.texts.labelSmall?.copyWith(color: Colors.white70, fontSize: 11)),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                              activeTrackColor: colors.accent,
                              inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                              thumbColor: colors.accent,
                              overlayColor: colors.accent.withValues(alpha: 0.2),
                            ),
                            child: Slider(
                              value: duration > 0 ? position / duration : 0,
                              onChanged: duration > 0 ? (fraction) => _seekTo(duration * fraction) : null,
                            ),
                          ),
                        ),
                        Text(_format(duration), style: context.texts.labelSmall?.copyWith(color: Colors.white70, fontSize: 11)),
                        const SizedBox(width: 10),
                        Pressable(
                          onTap: _cycleSpeed,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                            ),
                            child: Text('${_speed}x', style: context.texts.labelSmall?.copyWith(color: Colors.white, fontSize: 10.5)),
                          ),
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


/// mpv tracks, chapters, audio/subtitle sync and subtitle style sheet.
class _MpvExtrasSheet extends StatefulWidget {
  const _MpvExtrasSheet({required this.onSeek});
  final ValueChanged<double> onSeek;

  @override
  State<_MpvExtrasSheet> createState() => _MpvExtrasSheetState();
}

class _MpvExtrasSheetState extends State<_MpvExtrasSheet> {
  bool _loading = true;
  final List<({String id, String label, bool selected})> _audio = [];
  final List<({String id, String label, bool selected})> _subs = [];
  final List<({String title, double time})> _chapters = [];
  double _audioDelay = 0;
  double _subDelay = 0;
  int _subFontSize = 46;
  bool _subBold = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<int> _count(String property) async => int.tryParse((await MpvService.getProperty(property)) ?? '') ?? 0;

  Future<void> _load() async {
    try {
      final tracks = await _count('track-list/count');
      for (var i = 0; i < tracks; i++) {
        final type = await MpvService.getProperty('track-list/$i/type');
        if (type != 'audio' && type != 'sub') continue;
        final id = await MpvService.getProperty('track-list/$i/id') ?? '${i + 1}';
        final title = await MpvService.getProperty('track-list/$i/title') ?? '';
        final lang = await MpvService.getProperty('track-list/$i/lang') ?? '';
        final codec = await MpvService.getProperty('track-list/$i/codec') ?? '';
        final selected = (await MpvService.getProperty('track-list/$i/selected')) == 'yes';
        final label = [if (title.isNotEmpty) title else (lang.isNotEmpty ? lang : 'Track $id'), if (lang.isNotEmpty && title.isNotEmpty) lang, if (codec.isNotEmpty) codec.toUpperCase()].where((p) => p.isNotEmpty).join(' · ');
        final entry = (id: id, label: label, selected: selected);
        if (type == 'audio') {
          _audio.add(entry);
        } else {
          _subs.add(entry);
        }
      }
      final chapters = await _count('chapter-list/count');
      for (var i = 0; i < chapters; i++) {
        final title = await MpvService.getProperty('chapter-list/$i/title') ?? 'Chapter ${i + 1}';
        final time = double.tryParse(await MpvService.getProperty('chapter-list/$i/time') ?? '') ?? 0;
        _chapters.add((title: title, time: time));
      }
      _audioDelay = double.tryParse(await MpvService.getProperty('audio-delay') ?? '') ?? 0;
      _subDelay = double.tryParse(await MpvService.getProperty('sub-delay') ?? '') ?? 0;
      _subFontSize = int.tryParse(await MpvService.getProperty('sub-font-size') ?? '') ?? 46;
      _subBold = (await MpvService.getProperty('sub-bold')) == 'yes';
    } catch (_) {
      // Properties unavailable; show what loaded.
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _applyStyle() async {
    final props = subtitleStyleProperties(SubtitleStyle(fontSize: _subFontSize.toDouble(), bold: _subBold, overrideAss: true));
    for (final entry in props.entries) {
      await MpvService.setProperty(entry.key, entry.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(color: colors.surfaceHigh, borderRadius: BorderRadius.circular(26), border: Border.all(color: colors.lineStrong)),
        child: _loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('mpv tracks & sync', style: context.texts.titleMedium),
                    if (_audio.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text('Audio track', style: context.texts.labelMedium),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final track in _audio)
                          AuroraChip(
                            label: track.label,
                            selected: track.selected,
                            onTap: () async {
                              await MpvService.setProperty('aid', track.id);
                              setState(() {
                                for (var i = 0; i < _audio.length; i++) {
                                  final t = _audio[i];
                                  _audio[i] = (id: t.id, label: t.label, selected: t.id == track.id);
                                }
                              });
                            },
                          ),
                      ]),
                    ],
                    if (_subs.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text('Subtitle track', style: context.texts.labelMedium),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        AuroraChip(label: 'Off', selected: _subs.every((s) => !s.selected), onTap: () async {
                          await MpvService.setProperty('sid', 'no');
                          setState(() { for (var i = 0; i < _subs.length; i++) { final t = _subs[i]; _subs[i] = (id: t.id, label: t.label, selected: false); } });
                        }),
                        for (final track in _subs)
                          AuroraChip(
                            label: track.label,
                            selected: track.selected,
                            onTap: () async {
                              await MpvService.setProperty('sid', track.id);
                              setState(() { for (var i = 0; i < _subs.length; i++) { final t = _subs[i]; _subs[i] = (id: t.id, label: t.label, selected: t.id == track.id); } });
                            },
                          ),
                      ]),
                    ],
                    if (_chapters.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text('Chapters', style: context.texts.labelMedium),
                      const SizedBox(height: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 150),
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final chapter in _chapters)
                              ListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                title: Text(chapter.title, style: context.texts.bodySmall?.copyWith(fontSize: 12)),
                                trailing: Text('${chapter.time.floor() ~/ 60}:${(chapter.time.floor() % 60).toString().padLeft(2, '0')}', style: context.texts.labelSmall?.copyWith(color: colors.muted)),
                                onTap: () => widget.onSeek(chapter.time),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text('Audio delay · ${(_audioDelay * 1000).round()} ms', style: context.texts.labelMedium),
                    const SizedBox(height: 4),
                    Row(children: [
                      AuroraChip(label: '−0.1', onTap: () async { _audioDelay = double.parse((_audioDelay - 0.1).toStringAsFixed(2)); await MpvService.setProperty('audio-delay', '$_audioDelay'); setState(() {}); }),
                      const SizedBox(width: 6),
                      AuroraChip(label: '+0.1', onTap: () async { _audioDelay = double.parse((_audioDelay + 0.1).toStringAsFixed(2)); await MpvService.setProperty('audio-delay', '$_audioDelay'); setState(() {}); }),
                      const SizedBox(width: 10),
                      AuroraChip(label: 'Reset', onTap: () async { _audioDelay = 0; await MpvService.setProperty('audio-delay', '0'); setState(() {}); }),
                    ]),
                    const SizedBox(height: 10),
                    Text('Subtitle delay · ${(_subDelay * 1000).round()} ms', style: context.texts.labelMedium),
                    const SizedBox(height: 4),
                    Row(children: [
                      AuroraChip(label: '−0.1', onTap: () async { _subDelay = double.parse((_subDelay - 0.1).toStringAsFixed(2)); await MpvService.setProperty('sub-delay', '$_subDelay'); setState(() {}); }),
                      const SizedBox(width: 6),
                      AuroraChip(label: '+0.1', onTap: () async { _subDelay = double.parse((_subDelay + 0.1).toStringAsFixed(2)); await MpvService.setProperty('sub-delay', '$_subDelay'); setState(() {}); }),
                      const SizedBox(width: 10),
                      AuroraChip(label: 'Reset', onTap: () async { _subDelay = 0; await MpvService.setProperty('sub-delay', '0'); setState(() {}); }),
                    ]),
                    const SizedBox(height: 10),
                    Text('Subtitle style', style: context.texts.labelMedium),
                    const SizedBox(height: 4),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      AuroraChip(label: 'A−', onTap: () async { _subFontSize = (_subFontSize - 2).clamp(20, 96); await _applyStyle(); setState(() {}); }),
                      AuroraChip(label: 'A+', onTap: () async { _subFontSize = (_subFontSize + 2).clamp(20, 96); await _applyStyle(); setState(() {}); }),
                      AuroraChip(label: 'Bold', selected: _subBold, onTap: () async { _subBold = !_subBold; await _applyStyle(); setState(() {}); }),
                    ]),
                  ],
                ),
              ),
      ),
    );
  }
}
