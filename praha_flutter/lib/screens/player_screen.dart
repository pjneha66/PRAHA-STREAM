import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../models/media_item.dart';
import '../navigation.dart';
import '../services/app_state.dart';
import '../services/intro_service.dart';
import '../services/network_tools_service.dart';
import '../services/now_playing.dart';
import '../services/playback_tuning.dart';
import '../services/player_extras.dart';
import '../services/scrobble_service.dart';
import '../services/subtitle_tools.dart';
import '../services/ui_bridge.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import 'mpv_player_screen.dart';

/// One playable stream plus the context needed to save progress and label it.
@immutable
class PlaybackSource {
  final String url;
  final String? mediaTitle;
  final String? subtitle;
  final String? sourceName;
  final MediaItem? media;
  final String? episodeLabel;
  final Map<String, String> headers;
  final List<PlayerChapter> chapters;
  final List<({double percent, double value})> heat;
  final List<IntroSegment> sponsors;
  final List<({double ms, String text})> lyrics;

  const PlaybackSource({
    required this.url,
    this.mediaTitle,
    this.subtitle,
    this.sourceName,
    this.media,
    this.episodeLabel,
    this.headers = const {},
    this.chapters = const [],
    this.heat = const [],
    this.sponsors = const [],
    this.lyrics = const [],
  });
}

const List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// The full-screen player. It plays a ranked queue of sources: when one fails
/// (or the user skips it) the next one starts on its own — the best source
/// plays first and a broken one gives way without leaving the film.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.queue, this.initialIndex = 0, this.forceMedia3 = false});

  final List<PlaybackSource> queue;
  final int initialIndex;

  /// Set when the user switched back from mpv, so the default-engine setting
  /// does not bounce the screen straight to mpv again.
  final bool forceMedia3;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  VideoPlayerController? _controller;
  int _index = 0;
  bool _initializing = true;
  bool _handlingError = false;
  String? _error;
  String? _notice;
  Timer? _noticeTimer;

  bool _showControls = true;
  Timer? _hideTimer;
  bool _cover = false;
  double _speed = 1.0;
  double _volume = 1.0;
  String? _flash;
  Timer? _flashTimer;
  Timer? _volumeHudTimer;
  bool _volumeHud = false;

  int _lastTickSecond = -1;
  int _lastSavedSecond = -1;
  Offset _doubleTapPosition = Offset.zero;
  AppState? _app;

  // Subtitles (WebVTT/SRT overlay), delay and style.
  List<SubtitleCue> _subtitleCues = const [];
  String? _subtitleName;
  String? _subtitleText;
  int _subtitleCursor = 0;
  double _subtitleDelay = 0;
  SubtitleStyle _subtitleStyle = defaultSubtitleStyle;
  Timer? _subtitleTimer;

  // IntroDB skip-intro and scrobbling.
  List<IntroSegment> _introSegments = const [];
  bool _introDismissed = false;
  bool _scrobbled = false;

  // Lock-screen controls and picture-in-picture.
  StreamSubscription<NowPlayingControl>? _nowPlayingSub;
  bool _pipAvailable = false;
  bool _nowPlayingShown = false;
  bool _lastNowPlayingPlaying = false;
  int _lastNowPlayingSecond = -1;
  String? _lyricText;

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
    NowPlayingService.instance.ensureInitialized();
    _nowPlayingSub = NowPlayingService.instance.controls.listen(_onNowPlayingControl);
    UiBridge.pipAvailable().then((value) {
      if (mounted && value) setState(() => _pipAvailable = true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _init();
    });
  }

  void _onNowPlayingControl(NowPlayingControl control) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    switch (control.action) {
      case 'play':
        controller.play();
        _pulseControls();
        break;
      case 'pause':
        controller.pause();
        _pulseControls();
        break;
      case 'seekTo':
        final target = Duration(milliseconds: (control.value ?? 0).round());
        controller.seekTo(target < Duration.zero ? Duration.zero : target);
        _pulseControls();
        break;
      case 'seekBy':
        final delta = Duration(milliseconds: (control.value ?? 0).round());
        final target = controller.value.position + delta;
        final clamped = target < Duration.zero
            ? Duration.zero
            : (target > controller.value.duration ? controller.value.duration : target);
        controller.seekTo(clamped);
        _pulseControls();
        break;
    }
  }

  void _updateLyric(int positionMs) {
    final lyrics = _source?.lyrics ?? const <({double ms, String text})>[];
    if (lyrics.isEmpty) {
      if (_lyricText != null) _lyricText = null;
      return;
    }
    String? active;
    for (final line in lyrics) {
      if (line.ms <= positionMs + 200) {
        active = line.text;
      } else {
        break;
      }
    }
    _lyricText = active;
  }

  Future<void> _openExternalPlayerSheet() async {
    final source = _source;
    if (source == null) return;
    _hideTimer?.cancel();
    final options = const [
      (label: 'Choose an app', package: ''),
      (label: 'VLC', package: 'org.videolan.vlc'),
      (label: 'mpv', package: 'is.xyz.mpv'),
      (label: 'MX Player', package: 'com.mxtech.videoplayer.ad'),
      (label: 'Just Player', package: 'com.brouken.player'),
    ];
    final picked = await showModalBottomSheet<({String label, String package})>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final colors = context.praha;
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            decoration: BoxDecoration(color: colors.surfaceHigh, borderRadius: BorderRadius.circular(26), border: Border.all(color: colors.lineStrong)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Open in another player', style: context.texts.titleMedium),
                const SizedBox(height: 8),
                for (final option in options)
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.open_in_new_rounded, size: 18, color: colors.accent),
                    title: Text(option.label, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                    onTap: () => Navigator.of(context).pop(option),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    var url = source.url;
    if (source.headers.isNotEmpty) {
      final proxied = await NetworkToolsService.proxyStreamUrl(source.url, source.headers);
      if (proxied.isNotEmpty) url = proxied;
    }
    final opened = await UiBridge.openExternalPlayer(url, title: source.mediaTitle ?? '', package: picked.package);
    if (!opened && mounted) {
      _showNotice(picked.package.isEmpty ? 'No video player is installed.' : '${picked.label} is not installed.');
    }
    _pulseControls();
  }

  void _publishNowPlaying() {
    final controller = _controller;
    final source = _source;
    if (controller == null || !controller.value.isInitialized || source == null) return;
    final value = controller.value;
    final title = source.mediaTitle ?? source.media?.title ?? source.sourceName ?? 'PRAHA STREAM';
    final subtitle = [source.subtitle, source.sourceName].whereType<String>().where((part) => part.isNotEmpty).toSet().join(' · ');
    final artwork = source.media?.posterUrl;
    final args = (
      title: title,
      subtitle: subtitle.isEmpty ? null : subtitle,
      artworkUrl: artwork == null || artwork.isEmpty ? null : artwork,
      isPlaying: value.isPlaying,
      positionMs: value.position.inMilliseconds,
      durationMs: value.duration.inMilliseconds,
    );
    if (!_nowPlayingShown) {
      _nowPlayingShown = true;
      NowPlayingService.instance.show(
        title: args.title,
        subtitle: args.subtitle,
        artworkUrl: args.artworkUrl,
        isPlaying: args.isPlaying,
        positionMs: args.positionMs,
        durationMs: args.durationMs,
      );
    } else {
      NowPlayingService.instance.update(
        title: args.title,
        subtitle: args.subtitle,
        artworkUrl: args.artworkUrl,
        isPlaying: args.isPlaying,
        positionMs: args.positionMs,
        durationMs: args.durationMs,
      );
    }
    _lastNowPlayingPlaying = value.isPlaying;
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

  Future<void> _disposeController() async {
    final old = _controller;
    _controller = null;
    if (old == null) return;
    old.removeListener(_onTick);
    try {
      await old.pause();
    } catch (_) {
      // The surface may already be gone.
    }
    await old.dispose();
  }

  void _persistProgress(VideoPlayerController controller) {
    final source = _source;
    final media = source?.media;
    if (media == null || !controller.value.isInitialized) return;
    final position = controller.value.position.inMilliseconds / 1000;
    final duration = controller.value.duration.inMilliseconds / 1000;
    if (duration <= 0) return;
    if (!mounted) return;
    _app?.saveProgress(media, position, duration, episodeLabel: source?.episodeLabel);
    final fraction = position / duration;
    final app = _app;
    if (!_scrobbled && fraction >= 0.75 && app != null) {
      _scrobbled = true;
      ScrobbleService.scrobble(
        media: media,
        fraction: fraction,
        episodeLabel: source?.episodeLabel,
        settings: app.settings,
      ).ignore();
    }
  }

  Future<void> _loadIntro(PlaybackSource source) async {
    _introSegments = const [];
    _introDismissed = false;
    _scrobbled = false;
    final media = source.media;
    if (media == null) return;
    var season = 0;
    var episode = 0;
    final label = source.episodeLabel ?? '';
    final match = RegExp(r'S(\d+).*?E(\d+)', caseSensitive: false).firstMatch(label);
    if (match != null) {
      season = int.tryParse(match.group(1)!) ?? 0;
      episode = int.tryParse(match.group(2)!) ?? 0;
    }
    final imdbId = media.imdbId ?? (media.stremioId.startsWith('tt') ? media.stremioId : null);
    if (imdbId == null || season <= 0 || episode <= 0) return;
    final intro = IntroService();
    try {
      final segments = await intro.fetchSegments(imdbId: imdbId, season: season, episode: episode);
      if (mounted) setState(() => _introSegments = segments);
    } finally {
      intro.dispose();
    }
  }

  void _startSubtitleTimer() {
    _subtitleTimer?.cancel();
    if (_subtitleCues.isEmpty) {
      _subtitleText = null;
      return;
    }
    _subtitleTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      final controller = _controller;
      if (controller == null || !controller.value.isInitialized) return;
      final positionMs = controller.value.position.inMilliseconds - (_subtitleDelay * 1000).round();
      String? next;
      if (positionMs >= 0) {
        // Cues are sorted; keep a cursor near the current position.
        if (_subtitleCursor >= _subtitleCues.length) _subtitleCursor = 0;
        while (_subtitleCursor < _subtitleCues.length && _subtitleCues[_subtitleCursor].startMs > positionMs) {
          _subtitleCursor = 0;
          break;
        }
        for (var i = 0; i < _subtitleCues.length; i++) {
          final cue = _subtitleCues[i];
          if (cue.endMs <= positionMs) continue;
          if (cue.startMs > positionMs) break;
          next = cue.text;
          break;
        }
      }
      if (next != _subtitleText && mounted) setState(() => _subtitleText = next);
    });
  }

  Future<void> _loadSubtitleFromInput(String input) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return;
    try {
      String content;
      String name;
      if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
        final response = await http.get(Uri.parse(trimmed)).timeout(const Duration(seconds: 20));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw Exception('HTTP ${response.statusCode}');
        }
        content = decodeSubtitleBytes(response.bodyBytes);
        final segments = Uri.parse(trimmed).pathSegments;
        name = segments.isEmpty ? 'Subtitle' : segments.last;
      } else {
        content = trimmed;
        name = 'Subtitle';
      }
      final cues = parseSubtitleCues(content);
      if (cues.isEmpty) {
        _showNotice('No subtitle cues were found in that file.');
        return;
      }
      setState(() {
        _subtitleCues = cues;
        _subtitleName = name;
        _subtitleDelay = 0;
        _subtitleCursor = 0;
        _subtitleText = null;
      });
      _startSubtitleTimer();
      _pulseControls();
    } catch (error) {
      _showNotice('Subtitle could not be loaded: $error');
    }
  }

  void _clearSubtitle() {
    _subtitleTimer?.cancel();
    setState(() {
      _subtitleCues = const [];
      _subtitleName = null;
      _subtitleText = null;
    });
  }

  Future<void> _init() async {
    if (widget.queue.isEmpty) {
      setState(() {
        _initializing = false;
        _error = 'No playable source was provided.';
      });
      return;
    }
    final autoSource = widget.queue[_index.clamp(0, widget.queue.length - 1)];
    final tuning = Platform.isAndroid ? await PlaybackTuning.load() : null;
    final tuningActive = tuning != null && (tuning.nightMode || tuning.peakLimiter || tuning.bufferMb != 128);
    if (!widget.forceMedia3 &&
        ((_app?.settings.preferMpv ?? false) || tuningActive) &&
        Platform.isAndroid &&
        RegExp(r'^https?://').hasMatch(autoSource.url)) {
      if (mounted) {
        Navigator.of(context).pushReplacement(
          prahaRoute(MpvPlayerScreen(queue: widget.queue, initialIndex: _index)),
        );
      }
      return;
    }
    setState(() {
      _initializing = true;
      _error = null;
      _handlingError = false;
      _showControls = true;
      _lastTickSecond = -1;
      _lastSavedSecond = -1;
    });
    await _disposeController();
    final source = widget.queue[_index];
    final isLocal = source.url.startsWith('/') || source.url.startsWith('file://');
    final localFile = isLocal
        ? File(source.url.startsWith('file://') ? Uri.parse(source.url).toFilePath() : source.url)
        : null;
    final controller = localFile != null
        ? VideoPlayerController.file(localFile, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false))
        : VideoPlayerController.networkUrl(
            Uri.parse(source.url),
            httpHeaders: source.headers,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
          );
    _controller = controller;
    controller.addListener(_onTick);
    try {
      await controller.initialize();
      if (!mounted || _controller != controller) return;
      if (controller.value.hasError) {
        _fail(errorMessage: controller.value.errorDescription ?? 'This source could not be played.');
        return;
      }
      await controller.setPlaybackSpeed(_speed);
      await controller.setVolume(_volume);
      final media = source.media;
      if (media != null) {
        final progress = _app?.progressFor(media);
        final resume = progress?.position ?? 0;
        if (resume > 5 && resume < controller.value.duration.inSeconds - 10) {
          await controller.seekTo(Duration(seconds: resume.round()));
        }
      }
      await controller.play();
      if (!mounted || _controller != controller) return;
      setState(() => _initializing = false);
      _nowPlayingShown = false;
      _publishNowPlaying();
      _scheduleHide();
      _loadIntro(source);
    } catch (error) {
      if (!mounted || _controller != controller) return;
      _fail(errorMessage: 'This source could not be played.');
    }
  }

  void _onTick() {
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    if (value.hasError && !_handlingError && !_initializing) {
      _fail(errorMessage: value.errorDescription ?? 'Playback stopped with an error.');
      return;
    }
    if (!value.isInitialized) return;
    final second = value.position.inSeconds;
    if (second != _lastTickSecond && mounted) {
      _lastTickSecond = second;
      _updateLyric(value.position.inMilliseconds);
      setState(() {});
    }
    if (value.isPlaying != _lastNowPlayingPlaying || second != _lastNowPlayingSecond) {
      _lastNowPlayingSecond = second;
      _publishNowPlaying();
    }
    if (value.isPlaying && second != _lastSavedSecond && second % 4 == 0) {
      _lastSavedSecond = second;
      _persistProgress(controller);
    }
    if (value.isCompleted && second != _lastSavedSecond) {
      _lastSavedSecond = second;
      _persistProgress(controller);
    }
  }

  void _fail({required String errorMessage}) {
    if (_handlingError) return;
    _handlingError = true;
    if (_index + 1 < widget.queue.length) {
      final nextIndex = _index + 1;
      _showNotice('“${_source?.sourceName ?? 'Source'}” failed — trying source ${nextIndex + 1} of ${widget.queue.length}');
      setState(() => _index = nextIndex);
      _init();
    } else {
      setState(() {
        _initializing = false;
        _error = widget.queue.length > 1
            ? 'None of the ${widget.queue.length} sources could be played.'
            : errorMessage;
      });
    }
  }

  Future<void> _switchSource() async {
    if (widget.queue.length < 2) return;
    _persistProgressIfPossible();
    setState(() {
      _index = (_index + 1) % widget.queue.length;
      _handlingError = false;
    });
    _showNotice('Switching to ${_source?.sourceName ?? 'source ${_index + 1}'}');
    await _init();
  }

  void _persistProgressIfPossible() {
    final controller = _controller;
    if (controller != null) _persistProgress(controller);
  }

  void _showNotice(String message) {
    _noticeTimer?.cancel();
    if (mounted) setState(() => _notice = message);
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showControls && !_initializing) setState(() => _showControls = false);
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHide();
  }

  void _pulseControls() {
    if (!_showControls) setState(() => _showControls = true);
    _scheduleHide();
  }

  Future<void> _seekBy(Duration delta, {bool left = true}) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final target = controller.value.position + delta;
    final max = controller.value.duration;
    var clamped = target < Duration.zero ? Duration.zero : target;
    if (clamped > max) clamped = max;
    await controller.seekTo(clamped);
    _pulseControls();
    _showFlash(delta.isNegative ? '−${delta.inSeconds.abs()}s' : '+${delta.inSeconds}s', left);
  }

  void _showFlash(String text, bool left) {
    _flashTimer?.cancel();
    setState(() => _flash = '$text|${left ? 'l' : 'r'}');
    _flashTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  void _handleVolumeDrag(DragUpdateDetails details) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final next = (_volume - details.delta.dy / 240).clamp(0.0, 1.0);
    if (next == _volume) return;
    setState(() {
      _volume = next;
      _volumeHud = true;
    });
    controller.setVolume(next);
    _volumeHudTimer?.cancel();
    _volumeHudTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _volumeHud = false);
    });
  }

  Future<void> _openSpeedSheet() async {
    _hideTimer?.cancel();
    final selected = await showModalBottomSheet<double>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final colors = context.praha;
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            decoration: BoxDecoration(
              color: colors.surfaceHigh,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: colors.lineStrong),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Playback speed', style: context.texts.titleMedium),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final speed in _speeds)
                      AuroraChip(
                        label: speed == 1.0 ? 'Normal' : '${speed}x',
                        selected: (speed - _speed).abs() < 0.001,
                        onTap: () => Navigator.of(context).pop(speed),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected != null && mounted) {
      setState(() => _speed = selected);
      await _controller?.setPlaybackSpeed(selected);
    }
    _pulseControls();
  }

  Future<void> _openSubtitleSheet() async {
    _hideTimer?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        final colors = sheetContext.praha;
        return StatefulBuilder(builder: (context, setSheet) {
          void refresh([VoidCallback? change]) {
            change?.call();
            setSheet(() {});
            if (mounted) setState(() {});
            _startSubtitleTimer();
          }

          final style = clampSubtitleStyle(_subtitleStyle);
          return SafeArea(
            top: false,
            child: Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              decoration: BoxDecoration(
                color: colors.surfaceHigh,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: colors.lineStrong),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _subtitleCues.isEmpty ? 'Subtitles' : 'Subtitles · ${_subtitleName ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.texts.titleMedium,
                          ),
                        ),
                        if (_subtitleCues.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              _clearSubtitle();
                              refresh();
                            },
                            child: const Text('Remove'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        GradientButton(
                          label: _subtitleCues.isEmpty ? 'Add subtitle' : 'Load another',
                          icon: Icons.subtitles_rounded,
                          height: 38,
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            _promptSubtitle();
                          },
                        ),
                        if (_subtitleCues.isNotEmpty && _subtitleText == null)
                          AuroraChip(
                            label: 'Resync now',
                            selected: false,
                            onTap: () => refresh(),
                          ),
                      ],
                    ),
                    if (_subtitleCues.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text('Sync · ${formatSubtitleDelay(_subtitleDelay)}', style: context.texts.labelMedium),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          GlassIconButton(
                            icon: Icons.remove_rounded,
                            size: 38,
                            iconSize: 17,
                            tooltip: 'Earlier',
                            onTap: () => refresh(() => _subtitleDelay = stepSubtitleDelay(_subtitleDelay, -1)),
                          ),
                          const SizedBox(width: 8),
                          Text(formatSubtitleDelay(_subtitleDelay), style: context.texts.titleSmall),
                          const SizedBox(width: 8),
                          GlassIconButton(
                            icon: Icons.add_rounded,
                            size: 38,
                            iconSize: 17,
                            tooltip: 'Later',
                            onTap: () => refresh(() => _subtitleDelay = stepSubtitleDelay(_subtitleDelay, 1)),
                          ),
                          const Spacer(),
                          AuroraChip(label: 'Reset', selected: false, onTap: () => refresh(() => _subtitleDelay = 0)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text('Style', style: context.texts.labelMedium),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          AuroraChip(
                            label: 'A-',
                            selected: false,
                            onTap: () => refresh(() => _subtitleStyle = clampSubtitleStyle(style.copyWith(fontSize: style.fontSize - 2))),
                          ),
                          const SizedBox(width: 6),
                          Text('${style.fontSize.round()} pt', style: context.texts.labelMedium),
                          const SizedBox(width: 6),
                          AuroraChip(
                            label: 'A+',
                            selected: false,
                            onTap: () => refresh(() => _subtitleStyle = clampSubtitleStyle(style.copyWith(fontSize: style.fontSize + 2))),
                          ),
                          const SizedBox(width: 10),
                          AuroraChip(
                            label: 'Bold',
                            selected: style.bold,
                            onTap: () => refresh(() => _subtitleStyle = clampSubtitleStyle(style.copyWith(bold: !style.bold))),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final level in const [0.0, 0.3, 0.6, 0.9])
                            AuroraChip(
                              label: 'Box ${(level * 100).round()}%',
                              selected: (style.background - level).abs() < 0.05,
                              onTap: () => refresh(() => _subtitleStyle = clampSubtitleStyle(style.copyWith(background: level))),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      'Load an SRT, VTT or ASS file by URL, or paste its text. Subtitles are drawn over the video and stay for every source in this session.',
                      style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ),
          );
        });
      },
    );
    _pulseControls();
  }

  Future<void> _promptSubtitle() async {
    final controller = TextEditingController();
    final input = await showDialog<String>(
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
                Text('Add subtitle', style: context.texts.titleLarge),
                const SizedBox(height: 6),
                Text('Paste a subtitle URL or the file’s text.', style: context.texts.bodySmall),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: colors.bgSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.lineStrong),
                  ),
                  child: TextField(
                    controller: controller,
                    autofocus: true,
                    maxLines: 4,
                    style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(12),
                      hintText: 'https://…/subs.srt or 1\\n00:00:01,000 --> …',
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    GradientButton(
                      label: 'Load',
                      height: 40,
                      onTap: () => Navigator.of(context).pop(controller.text),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    controller.dispose();
    if (input != null && input.trim().isNotEmpty) await _loadSubtitleFromInput(input);
  }

  Widget _buildLyricOverlay(PrahaColors colors) {
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0, 0.52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(99)),
            child: Text(_lyricText!, textAlign: TextAlign.center, style: context.texts.titleSmall?.copyWith(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }

  Widget? _buildSponsorSkip() {
    final controller = _controller;
    final source = _source;
    if (controller == null || !controller.value.isInitialized || source == null || source.sponsors.isEmpty) return null;
    final position = controller.value.position.inMilliseconds / 1000;
    IntroSegment? active;
    for (final segment in source.sponsors) {
      if (position >= segment.start && position < segment.end) active = segment;
    }
    if (active == null) return null;
    final segment = active;
    return Align(
      alignment: Alignment.topRight,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 108, right: 16),
          child: Pressable(
            scale: 0.94,
            onTap: () async {
              await controller.seekTo(Duration(milliseconds: (segment.end * 1000).round()));
              _pulseControls();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.fast_forward_rounded, color: Colors.white, size: 17),
                const SizedBox(width: 6),
                Text(segment.label, style: context.texts.labelMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSubtitleOverlay() {
    final text = _subtitleText;
    if (text == null) return const SizedBox.shrink();
    final screenHeight = MediaQuery.sizeOf(context).height;
    final style = clampSubtitleStyle(_subtitleStyle);
    final fontPx = (style.fontSize * screenHeight / 1080).clamp(11.0, 64.0);
    final outline = (style.borderSize * screenHeight / 1080 * 1.8).clamp(0.0, 8.0);
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0, 0.74),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: style.background),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: fontPx,
                fontWeight: style.bold ? FontWeight.w800 : FontWeight.w600,
                height: 1.2,
                shadows: outline > 0
                    ? [Shadow(color: Colors.black, blurRadius: outline, offset: Offset(0, outline / 2))]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget? _buildSkipIntro() {
    final controller = _controller;
    if (_introSegments.isEmpty || _introDismissed || controller == null || !controller.value.isInitialized) {
      return null;
    }
    final position = controller.value.position.inMilliseconds / 1000;
    IntroSegment? active;
    for (final segment in _introSegments) {
      if (position >= segment.start && position < segment.end) active = segment;
    }
    if (active == null) return null;
    final segment = active;
    return Align(
      alignment: Alignment.topRight,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 62, right: 16),
          child: Pressable(
            scale: 0.94,
            onTap: () async {
              setState(() => _introDismissed = true);
              await controller.seekTo(Duration(milliseconds: (segment.end * 1000).round()));
              _pulseControls();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.skip_next_rounded, color: Colors.white, size: 17),
                  const SizedBox(width: 6),
                  Text(segment.label, style: context.texts.labelMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _persistProgressIfPossible();
    _nowPlayingSub?.cancel();
    NowPlayingService.instance.hide();
    _hideTimer?.cancel();
    _noticeTimer?.cancel();
    _flashTimer?.cancel();
    _volumeHudTimer?.cancel();
    _subtitleTimer?.cancel();
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_onTick);
      controller.dispose();
    }
    _restoreSystemUi();
    super.dispose();
  }

  String _fmt(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    if (h > 0) return '$h:${two(m)}:${two(s)}';
    return '$m:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final source = _source;
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
                onDoubleTap: () {
                  final left = _doubleTapPosition.dx < width * 0.38;
                  _seekBy(Duration(seconds: left ? -10 : 10), left: left);
                },
                onVerticalDragUpdate: _handleVolumeDrag,
                child: Center(child: _videoSurface()),
              ),
              if (_initializing) const Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
              if (_error != null && !_initializing) _buildError(colors),
              if (_subtitleText != null && !_initializing && _error == null) _buildSubtitleOverlay(),
              if (_lyricText != null && _error == null && !_initializing) _buildLyricOverlay(colors),
              if (_error == null) ?_buildSkipIntro(),
              if (_error == null) ?_buildSponsorSkip(),
              if (_flash != null) _buildFlash(constraints),
              if (_volumeHud) _buildVolumeHud(colors),
              if (_notice != null) _buildNotice(colors),
              IgnorePointer(
                ignoring: !_showControls,
                child: AnimatedOpacity(
                  opacity: _showControls ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: _buildControls(colors, source),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _videoSurface() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return const SizedBox.shrink();
    final ratio = controller.value.aspectRatio <= 0 ? 16 / 9 : controller.value.aspectRatio;
    if (!_cover) {
      return Center(
        child: AspectRatio(aspectRatio: ratio, child: VideoPlayer(controller)),
      );
    }
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(width: ratio * 1000, height: 1000, child: VideoPlayer(controller)),
        ),
      ),
    );
  }

  Widget _buildFlash(BoxConstraints constraints) {
    final parts = _flash!.split('|');
    final text = parts.first;
    final left = parts.length > 1 && parts[1] == 'l';
    return IgnorePointer(
      child: Align(
        alignment: left ? const Alignment(-0.62, 0) : const Alignment(0.62, 0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            shape: BoxShape.circle,
          ),
          child: Text(
            text,
            style: context.texts.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }

  Widget _buildVolumeHud(PrahaColors colors) {
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0.86, -0.72),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_volume <= 0.01 ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white, size: 17),
              const SizedBox(width: 6),
              Text('${(_volume * 100).round()}%', style: context.texts.labelMedium?.copyWith(color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNotice(PrahaColors colors) {
    return Align(
      alignment: Alignment.topCenter,
      child: SafeArea(
        child: Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: colors.surfaceHigher.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: colors.lineStrong),
          ),
          child: Text(_notice!, style: context.texts.bodySmall?.copyWith(color: colors.text)),
        ),
      ),
    );
  }

  Widget _buildError(PrahaColors colors) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: GlassCard(
          padding: const EdgeInsets.all(20),
          radius: 24,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, color: colors.danger, size: 34),
              const SizedBox(height: 10),
              Text('Playback failed', style: context.texts.titleLarge),
              const SizedBox(height: 6),
              Text(_error!, textAlign: TextAlign.center, style: context.texts.bodyMedium),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  GradientButton(label: 'Retry', icon: Icons.refresh_rounded, height: 44, onTap: _init),
                  const SizedBox(width: 10),
                  GradientButton(
                    label: 'Back',
                    muted: true,
                    height: 44,
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControls(PrahaColors colors, PlaybackSource? source) {
    final controller = _controller;
    final value = controller?.value;
    final initialized = controller != null && value != null && value.isInitialized;
    final duration = initialized ? value.duration : Duration.zero;
    final position = initialized ? value.position : Duration.zero;
    final playing = initialized && value.isPlaying;
    final title = source?.mediaTitle ?? 'Now playing';
    final subtitle = source?.subtitle ?? source?.sourceName;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Container(
      decoration: const BoxDecoration(color: Colors.transparent),
      child: Column(
        children: [
          // Top bar.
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
                GlassIconButton(
                  icon: Icons.arrow_back_rounded,
                  size: 40,
                  iconSize: 19,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleMedium),
                      if (subtitle != null && subtitle.isNotEmpty)
                        Text(
                          subtitle,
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
                  GlassIconButton(
                    icon: Icons.skip_next_rounded,
                    size: 40,
                    iconSize: 20,
                    tooltip: 'Next source',
                    onTap: _switchSource,
                  ),
                  const SizedBox(width: 8),
                ],
                if (_pipAvailable && Platform.isAndroid) ...[
                  GlassIconButton(
                    icon: Icons.picture_in_picture_alt_rounded,
                    size: 40,
                    iconSize: 19,
                    tooltip: 'Picture in picture',
                    onTap: () {
                      final ratio = _controller?.value.aspectRatio ?? 16 / 9;
                      final safe = ratio.isFinite && ratio > 0 ? ratio : 16 / 9;
                      UiBridge.enterPip(
                        width: safe >= 1 ? 16 : 9,
                        height: safe >= 1 ? 9 : 16,
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                ],
                GlassIconButton(
                  icon: Icons.open_in_new_rounded,
                  size: 40,
                  iconSize: 19,
                  tooltip: 'Open in another player',
                  onTap: _openExternalPlayerSheet,
                ),
                const SizedBox(width: 8),
                GlassIconButton(
                  icon: Icons.subtitles_rounded,
                  size: 40,
                  iconSize: 19,
                  tooltip: _subtitleCues.isEmpty ? 'Add subtitle' : 'Subtitles',
                  onTap: _openSubtitleSheet,
                ),
                const SizedBox(width: 8),
                if (Platform.isAndroid && _source != null && RegExp(r'^https?://').hasMatch(_source!.url)) ...[
                  GlassIconButton(
                    icon: Icons.video_settings_rounded,
                    size: 40,
                    iconSize: 19,
                    tooltip: 'Play with mpv',
                    onTap: () {
                      _persistProgressIfPossible();
                      Navigator.of(context).pushReplacement(
                        prahaRoute(MpvPlayerScreen(queue: widget.queue, initialIndex: _index)),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                ],
                GlassIconButton(
                  icon: _cover ? Icons.fit_screen_rounded : Icons.aspect_ratio_rounded,
                  size: 40,
                  iconSize: 19,
                  tooltip: _cover ? 'Fit' : 'Fill',
                  onTap: () {
                    setState(() => _cover = !_cover);
                    _pulseControls();
                  },
                ),
              ],
            ),
          ),
          const Spacer(),
          // Centre transport.
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GlassIconButton(
                icon: Icons.replay_10_rounded,
                size: 54,
                iconSize: 26,
                onTap: () => _seekBy(const Duration(seconds: -10), left: true),
              ),
              const SizedBox(width: 26),
              Pressable(
                scale: 0.92,
                onTap: initialized
                    ? () {
                        if (value.isPlaying) {
                          controller.pause();
                        } else {
                          controller.play();
                        }
                        _pulseControls();
                      }
                    : null,
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: colors.accentGradient,
                    boxShadow: [
                      BoxShadow(color: colors.accent.withValues(alpha: 0.4), blurRadius: 30, offset: const Offset(0, 10)),
                    ],
                  ),
                  child: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: colors.accentInk,
                    size: 40,
                  ),
                ),
              ),
              const SizedBox(width: 26),
              GlassIconButton(
                icon: Icons.forward_10_rounded,
                size: 54,
                iconSize: 26,
                onTap: () => _seekBy(const Duration(seconds: 10), left: false),
              ),
            ],
          ),
          const Spacer(),
          // Bottom bar with the seek bar.
          Container(
            padding: EdgeInsets.fromLTRB(18, 30, 18, bottomInset + 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Colors.black.withValues(alpha: 0.85), Colors.transparent],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _SeekBar(
                  position: position,
                  duration: duration,
                  buffered: initialized && value.buffered.isNotEmpty ? value.buffered.last.end : Duration.zero,
                  accent: colors.accent,
                  accentAlt: colors.accentAlt,
                  marks: chapterMarks(source?.chapters ?? const [], duration.inSeconds.toDouble()),
                  heat: source?.heat ?? const [],
                  onSeek: (fraction) {
                    if (!initialized) return;
                    controller.seekTo(duration * fraction);
                    _pulseControls();
                  },
                ),
                if (source != null && source.chapters.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Builder(builder: (_) {
                    final chapter = chapterAt(source.chapters, position.inSeconds.toDouble()).current;
                    if (chapter == null) return const SizedBox.shrink();
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        chapter.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.texts.labelSmall?.copyWith(color: Colors.white70, fontSize: 10.5),
                      ),
                    );
                  }),
                ],
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(_fmt(position), style: context.texts.labelMedium?.copyWith(color: Colors.white)),
                    Text(' / ${_fmt(duration)}', style: context.texts.labelMedium?.copyWith(color: Colors.white54)),
                    const Spacer(),
                    Pressable(
                      scale: 0.92,
                      onTap: _openSpeedSheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                        ),
                        child: Text(
                          _speed == 1.0 ? '1x' : '${_speed}x',
                          style: context.texts.labelMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SeekBar extends StatelessWidget {
  const _SeekBar({
    required this.position,
    required this.duration,
    required this.buffered,
    required this.accent,
    required this.accentAlt,
    required this.onSeek,
    this.marks = const [],
    this.heat = const [],
  });

  final Duration position;
  final Duration duration;
  final Duration buffered;
  final Color accent;
  final Color accentAlt;
  final ValueChanged<double> onSeek;
  final List<ChapterMark> marks;
  final List<({double percent, double value})> heat;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final total = duration.inMilliseconds;
        final fraction = total <= 0 ? 0.0 : (position.inMilliseconds / total).clamp(0.0, 1.0);
        final bufferFraction = total <= 0 ? 0.0 : (buffered.inMilliseconds / total).clamp(0.0, 1.0);

        void seekAt(Offset local) {
          if (width <= 0) return;
          onSeek((local.dx / width).clamp(0.0, 1.0));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => seekAt(details.localPosition),
          onHorizontalDragStart: (details) => seekAt(details.localPosition),
          onHorizontalDragUpdate: (details) => seekAt(details.localPosition),
          child: SizedBox(
            height: 30,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                if (heat.isNotEmpty)
                  Positioned.fill(
                    child: CustomPaint(painter: _HeatPainter(heat)),
                  ),
                Container(
                  height: 4,
                  width: width * bufferFraction,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.32),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Container(
                  height: 4,
                  width: width * fraction,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [accent, accentAlt]),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                for (final mark in marks)
                  Positioned(
                    left: (width * mark.percent / 100).clamp(0.0, width - 2),
                    child: Container(
                      width: 2,
                      height: 11,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                Positioned(
                  left: (width - 14) * fraction,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.7), blurRadius: 12)],
                    ),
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


/// YouTube's "Most replayed" bars drawn behind the seek bar.
class _HeatPainter extends CustomPainter {
  _HeatPainter(this.heat);
  final List<({double percent, double value})> heat;

  @override
  void paint(Canvas canvas, Size size) {
    if (heat.isEmpty || size.width <= 0) return;
    final barWidth = (size.width / heat.length).clamp(1.0, 4.0);
    final paint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < heat.length; i++) {
      final entry = heat[i];
      final value = entry.value.clamp(0.0, 1.0);
      if (value < 0.05) continue;
      final x = (size.width * entry.percent / 100).clamp(0.0, size.width - 1);
      final h = 3 + value * 18;
      paint.color = Colors.white.withValues(alpha: 0.14 + value * 0.34);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h - 4, barWidth, h), const Radius.circular(2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeatPainter oldDelegate) => oldDelegate.heat != heat;
}
