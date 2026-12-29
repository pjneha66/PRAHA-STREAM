import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../services/dubbing_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';

/// Dub Studio — the full app's AI Dubbing screen, ported to Flutter: play a
/// video, load a subtitle file, optionally translate it with Google, then PRAHA
/// speaks each cue with the device's text-to-speech voice while the video's own
/// audio is lowered under it.
class DubStudioScreen extends StatefulWidget {
  const DubStudioScreen({super.key, this.initialVideoUrl});

  final String? initialVideoUrl;

  @override
  State<DubStudioScreen> createState() => _DubStudioScreenState();
}

class _DubStudioScreenState extends State<DubStudioScreen> {
  final DubbingService _service = DubbingService();
  late final TextEditingController _video = TextEditingController(text: widget.initialVideoUrl ?? '');
  final TextEditingController _key = TextEditingController();

  VideoPlayerController? _controller;
  List<DubCue> _cues = const [];
  List<DubCue> _voiceCues = const [];
  String _language = 'en';
  bool _translate = false;
  bool _busy = false;
  bool _loadingVideo = false;
  bool? _ttsAvailable;
  String? _error;
  String _line = '';
  DubCue? _activeCue;
  bool _dubOn = false;
  Timer? _tick;
  final AudioPlayer _voicePlayer = AudioPlayer();
  String _voiceMode = 'device';
  int _speakToken = 0;
  bool _piperReady = false;
  bool _piperInstalling = false;
  String? _piperNotice;

  @override
  void initState() {
    super.initState();
    DubTts.available().then((value) {
      if (mounted) setState(() => _ttsAvailable = value);
    });
    if ((widget.initialVideoUrl ?? '').isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadVideo();
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    DubTts.stop();
    _voicePlayer.dispose();
    _disposeVideo();
    _service.dispose();
    _video.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _disposeVideo() async {
    final old = _controller;
    _controller = null;
    if (old == null) return;
    try {
      await old.pause().timeout(const Duration(seconds: 2));
    } catch (_) {
      // The surface may already be gone.
    }
    await old.dispose();
  }

  Future<void> _loadVideo() async {
    final raw = _video.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _loadingVideo = true;
      _error = null;
    });
    _stopDub();
    await _disposeVideo();
    final isLocal = raw.startsWith('/') || raw.startsWith('file://');
    final localFile = isLocal ? File(raw.startsWith('file://') ? Uri.parse(raw).toFilePath() : raw) : null;
    final controller = localFile != null
        ? VideoPlayerController.file(localFile)
        : VideoPlayerController.networkUrl(Uri.parse(raw));
    _controller = controller;
    try {
      await controller.initialize();
      if (!mounted || _controller != controller) return;
      controller.addListener(_syncDub);
      setState(() => _loadingVideo = false);
      _tick = Timer.periodic(const Duration(milliseconds: 120), (_) => _syncDub());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingVideo = false;
        _error = 'This video could not play on this device.';
      });
    }
  }

  void _restore() {
    _speakToken++;
    DubTts.stop();
    try {
      _voicePlayer.stop();
    } catch (_) {
      // The voice player may be gone.
    }
    _activeCue = null;
    if (mounted) setState(() => _line = '');
    final controller = _controller;
    if (controller != null) {
      try {
        controller.setVolume(1.0);
      } catch (_) {
        // The player may be gone.
      }
    }
  }

  void _stopDub() {
    _dubOn = false;
    _restore();
  }

  void _syncDub() {
    final controller = _controller;
    if (!_dubOn || controller == null || !controller.value.isInitialized) return;
    final value = controller.value;
    if (!value.isPlaying) {
      if (_activeCue != null) _restore();
      return;
    }
    if (_voiceCues.isEmpty) return;
    final now = value.position.inMilliseconds / 1000;
    DubCue? cue;
    for (final item in _voiceCues) {
      if (item.start <= now && now < item.end) {
        cue = item;
        break;
      }
    }
    if (cue == _activeCue) return;
    _restore();
    if (cue == null) return;
    _activeCue = cue;
    setState(() => _line = cue!.text);
    try {
      controller.setVolume(0.27);
    } catch (_) {
      // Volume is best-effort.
    }
    if (_voiceMode == 'google') {
      _speakGoogle(cue, DubbingService.speechRate(cue, value.playbackSpeed));
    } else if (_voiceMode == 'piper') {
      _speakPiper(cue);
    } else {
      DubTts.speak(cue.text, _language, DubbingService.speechRate(cue, value.playbackSpeed));
    }
  }

  Future<void> _selectVoiceMode(String mode) async {
    if (_voiceMode == mode) return;
    _stopDub();
    setState(() {
      _voiceMode = mode;
      _piperNotice = null;
    });
    if (mode == 'piper') await _refreshPiper();
  }

  Future<void> _refreshPiper() async {
    if (!DubTts.piperLanguages.contains(_language)) {
      if (mounted) {
        setState(() {
          _piperReady = false;
          _piperNotice = 'Piper voices exist for English and Hindi.';
        });
      }
      return;
    }
    final ready = await DubTts.piperReady(_language);
    if (!mounted) return;
    setState(() {
      _piperReady = ready;
      _piperNotice = ready ? null : 'Install the offline voice pack to use Piper.';
    });
  }

  Future<void> _installPiper() async {
    if (_piperInstalling) return;
    setState(() {
      _piperInstalling = true;
      _piperNotice = null;
    });
    try {
      final ok = await DubTts.piperInstall(_language);
      if (!mounted) return;
      setState(() {
        _piperInstalling = false;
        _piperReady = ok;
        _piperNotice = ok ? null : 'The voice pack could not be installed.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _piperInstalling = false;
        _piperNotice = error is DubException ? error.message : 'The voice pack could not be downloaded.';
      });
    }
  }

  Future<void> _speakPiper(DubCue cue) async {
    final token = ++_speakToken;
    final bytes = await DubTts.piperVoice(cue.text, _language);
    if (!mounted || token != _speakToken || !_dubOn) return;
    if (bytes == null || bytes.isEmpty) return;
    try {
      await _voicePlayer.stop();
      await _voicePlayer.play(BytesSource(Uint8List.fromList(bytes), mimeType: 'audio/wav'), volume: 1.0);
    } catch (_) {
      // A failed clip stays silent; the cue text is still shown.
    }
  }

  Future<void> _speakGoogle(DubCue cue, double rate) async {
    final token = ++_speakToken;
    final bytes = await DubTts.googleVoice(cue.text, _language);
    if (!mounted || token != _speakToken || !_dubOn) return;
    if (bytes == null || bytes.isEmpty) return;
    try {
      await _voicePlayer.stop();
      await _voicePlayer.play(BytesSource(Uint8List.fromList(bytes), mimeType: 'audio/mpeg'), volume: 1.0);
    } catch (_) {
      // A failed clip stays silent; the cue text is still shown.
    }
  }

  Future<void> _loadSubtitlesFromText(String raw) async {
    final parsed = DubbingService.parseDubCues(raw);
    if (!mounted) return;
    setState(() {
      _cues = parsed;
      _voiceCues = const [];
      _dubOn = false;
      _error = parsed.isEmpty ? 'The subtitle file contains no readable cues.' : null;
    });
  }

  Future<void> _pasteSubtitles() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return AlertDialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Paste subtitles', style: context.texts.titleLarge?.copyWith(fontSize: 18)),
          content: SizedBox(
            width: double.maxFinite,
            child: TextField(
              controller: controller,
              maxLines: 8,
              style: context.texts.bodySmall?.copyWith(fontSize: 12),
              decoration: InputDecoration(
                hintText: 'SRT, VTT or ASS text…',
                hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim),
                filled: true,
                fillColor: colors.bgSoft,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Cancel', style: context.texts.labelLarge?.copyWith(color: colors.muted))),
            TextButton(onPressed: () => Navigator.of(context).pop(controller.text), child: Text('Load', style: context.texts.labelLarge?.copyWith(color: colors.accent))),
          ],
        );
      },
    );
    controller.dispose();
    if (text != null && text.trim().isNotEmpty) await _loadSubtitlesFromText(text);
  }

  Future<void> _loadSubtitlesFromUrl() async {
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return AlertDialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Subtitle URL', style: context.texts.titleLarge?.copyWith(fontSize: 18)),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: context.texts.bodySmall?.copyWith(fontSize: 13),
            decoration: InputDecoration(
              hintText: 'https://…/subtitles.srt',
              hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim),
              filled: true,
              fillColor: colors.bgSoft,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Cancel', style: context.texts.labelLarge?.copyWith(color: colors.muted))),
            TextButton(onPressed: () => Navigator.of(context).pop(controller.text.trim()), child: Text('Load', style: context.texts.labelLarge?.copyWith(color: colors.accent))),
          ],
        );
      },
    );
    controller.dispose();
    if (url == null || url.isEmpty || !mounted) return;
    try {
      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        setState(() => _error = 'The subtitle server answered ${response.statusCode}.');
        return;
      }
      final bytes = response.bodyBytes;
      String text;
      try {
        text = utf8.decode(bytes);
      } catch (_) {
        text = latin1.decode(bytes);
      }
      await _loadSubtitlesFromText(text);
    } catch (_) {
      if (mounted) setState(() => _error = 'The subtitles could not be fetched.');
    }
  }

  Future<void> _pickLanguage() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.praha.bgSoft,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
              child: Text('Voice language', style: context.texts.titleLarge),
            ),
            for (final language in DubbingService.languages)
              Pressable(
                onTap: () => Navigator.of(context).pop(language.code),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: BoxDecoration(
                    color: _language == language.code ? context.praha.accent.withValues(alpha: 0.14) : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          language.name,
                          style: context.texts.titleSmall?.copyWith(fontSize: 13.5, color: _language == language.code ? context.praha.accent : context.praha.text),
                        ),
                      ),
                      if (_language == language.code) Icon(Icons.check_circle_rounded, size: 18, color: context.praha.accent),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _stopDub();
    setState(() {
      _language = picked;
      _voiceCues = const [];
    });
    if (_voiceMode == 'piper') await _refreshPiper();
  }

  Future<void> _prepare() async {
    final controller = _controller;
    if (controller == null) return;
    _stopDub();
    try {
      await controller.pause();
    } catch (_) {
      // The player may already be paused.
    }
    setState(() {
      _busy = true;
      _error = null;
      _voiceCues = const [];
    });
    try {
      final cues = _translate ? await _service.translateCues(_cues, _language, key: _key.text.trim()) : _cues;
      if (!mounted) return;
      setState(() {
        _voiceCues = cues;
        _busy = false;
      });
    } on DubException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not prepare the dub.';
      });
    }
  }

  void _enableDub() {
    if (_voiceCues.isEmpty) return;
    setState(() => _dubOn = true);
    _controller?.play();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    final languageName = DubbingService.languages.firstWhere((entry) => entry.code == _language).name;

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset > 0 ? 8 : 14, PrahaSpace.pageH, 40),
          children: [
            Row(
              children: [
                GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('AI Dubbing', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                      Text(
                        'PRAHA reads each cue aloud while the video audio dips',
                        style: context.texts.bodySmall?.copyWith(color: colors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (ready) ...[
              _buildPlayer(controller),
              const SizedBox(height: 16),
            ],
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Video', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _video,
                          style: context.texts.bodyLarge?.copyWith(fontSize: 13),
                          decoration: _fieldDecoration(colors, 'Video URL or local path'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GradientButton(
                        label: _loadingVideo ? 'Loading…' : (ready ? 'Reload' : 'Load'),
                        height: 44,
                        busy: _loadingVideo,
                        onTap: _loadingVideo ? null : _loadVideo,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('Subtitles', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _OutlineButton(label: _cues.isEmpty ? 'Paste subtitles' : 'Subtitles · ${_cues.length} cues', icon: Icons.subtitles_rounded, onTap: _pasteSubtitles),
                      _OutlineButton(label: 'From URL', icon: Icons.link_rounded, onTap: _loadSubtitlesFromUrl),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Pressable(
                          onTap: _pickLanguage,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: colors.bgSoft,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: colors.lineStrong),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.record_voice_over_rounded, size: 18, color: colors.accent),
                                const SizedBox(width: 10),
                                Expanded(child: Text('Voice · $languageName', style: context.texts.labelLarge?.copyWith(fontSize: 12.5))),
                                Icon(Icons.expand_more_rounded, size: 18, color: colors.muted),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      AuroraChip(
                        label: 'Device voice',
                        selected: _voiceMode == 'device',
                        onTap: () => _selectVoiceMode('device'),
                      ),
                      AuroraChip(
                        label: 'Google voice',
                        selected: _voiceMode == 'google',
                        onTap: () => _selectVoiceMode('google'),
                      ),
                      AuroraChip(
                        label: 'Piper voice (offline)',
                        selected: _voiceMode == 'piper',
                        onTap: () => _selectVoiceMode('piper'),
                      ),
                    ],
                  ),
                  if (_voiceMode == 'piper') ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _piperInstalling
                                ? 'Downloading the Piper voice pack…'
                                : (_piperNotice ?? 'Offline Piper voice is ready.'),
                            style: context.texts.bodySmall?.copyWith(
                              color: _piperReady ? colors.success : colors.muted,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        if (!_piperReady && DubTts.piperLanguages.contains(_language)) ...[
                          const SizedBox(width: 8),
                          GradientButton(
                            label: _piperInstalling ? 'Installing…' : 'Install voice',
                            height: 36,
                            busy: _piperInstalling,
                            onTap: _piperInstalling ? null : _installPiper,
                          ),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Translate subtitle text with Google',
                          style: context.texts.bodySmall?.copyWith(fontSize: 12.5),
                        ),
                      ),
                      Switch(
                        value: _translate,
                        onChanged: (value) {
                          _stopDub();
                          setState(() {
                            _translate = value;
                            _voiceCues = const [];
                          });
                        },
                      ),
                    ],
                  ),
                  if (_translate) ...[
                    const SizedBox(height: 4),
                    TextField(
                      controller: _key,
                      obscureText: true,
                      style: context.texts.bodyLarge?.copyWith(fontSize: 13),
                      decoration: _fieldDecoration(colors, 'Google Cloud API key (optional — free endpoint used when empty)'),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: GradientButton(
                          label: _busy ? 'Preparing…' : 'Prepare dub',
                          icon: Icons.auto_awesome_rounded,
                          height: 46,
                          busy: _busy,
                          onTap: (_busy || !ready || _cues.isEmpty || _ttsAvailable != true) ? null : _prepare,
                        ),
                      ),
                      if (_voiceCues.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        _OutlineButton(label: 'Turn off dub', icon: Icons.stop_rounded, onTap: _stopDub),
                      ],
                    ],
                  ),
                  if (_voiceCues.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _dubOn
                                ? '${_voiceCues.length} cues ready · dubbing on'
                                : '${_voiceCues.length} cues ready. Press Play.',
                            style: context.texts.bodySmall?.copyWith(color: colors.accent, fontSize: 12),
                          ),
                        ),
                        _OutlineButton(label: _dubOn ? 'Replay' : 'Play with dub', icon: Icons.play_arrow_rounded, onTap: _enableDub),
                      ],
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
                  ],
                  if (_ttsAvailable == false) ...[
                    const SizedBox(height: 10),
                    Text(
                      'No speech engine is available. Install or enable a text-to-speech engine on this device.',
                      style: context.texts.bodySmall?.copyWith(color: colors.muted),
                    ),
                  ],
                ],
              ),
            ),
            if (_line.isNotEmpty) ...[
              const SizedBox(height: 16),
              GlassCard(
                padding: const EdgeInsets.all(16),
                radius: 20,
                child: Text(_line, textAlign: TextAlign.center, style: context.texts.titleMedium?.copyWith(fontSize: 15, height: 1.4)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration(PrahaColors colors, String hint) => InputDecoration(
        isDense: true,
        filled: true,
        fillColor: colors.bgSoft,
        hintText: hint,
        hintStyle: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      );

  Widget _buildPlayer(VideoPlayerController controller) {
    final colors = context.praha;
    return GlassCard(
      padding: const EdgeInsets.all(10),
      radius: 22,
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: controller.value.aspectRatio == 0 ? 16 / 9 : controller.value.aspectRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  VideoPlayer(controller),
                  if (_line.isNotEmpty)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(10, 18, 10, 10),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Colors.black.withValues(alpha: 0.8), Colors.transparent],
                          ),
                        ),
                        child: Text(
                          _line,
                          textAlign: TextAlign.center,
                          style: context.texts.labelMedium?.copyWith(color: Colors.white, fontSize: 12),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () {
                        if (controller.value.isPlaying) {
                          controller.pause();
                          _restore();
                        } else {
                          controller.play();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final duration = value.duration.inMilliseconds;
              final position = value.position.inMilliseconds.clamp(0, duration == 0 ? 1 : duration).toDouble();
              return Row(
                children: [
                  GlassIconButton(
                    icon: value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 36,
                    iconSize: 18,
                    onTap: () {
                      if (value.isPlaying) {
                        controller.pause();
                        _restore();
                      } else {
                        controller.play();
                      }
                    },
                  ),
                  Expanded(
                    child: Slider(
                      value: duration == 0 ? 0 : position / duration,
                      activeColor: colors.accent,
                      onChanged: duration == 0
                          ? null
                          : (fraction) {
                              _restore();
                              controller.seekTo(Duration(milliseconds: (duration * fraction).round()));
                            },
                    ),
                  ),
                  Text(
                    '${value.position.inMinutes}:${(value.position.inSeconds % 60).toString().padLeft(2, '0')}',
                    style: context.texts.labelSmall?.copyWith(color: colors.muted, fontSize: 10.5),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _OutlineButton extends StatelessWidget {
  const _OutlineButton({required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: colors.surfaceHigh.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: colors.lineStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: colors.accent),
            const SizedBox(width: 6),
            Text(label, style: context.texts.labelMedium?.copyWith(color: colors.text, fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}
