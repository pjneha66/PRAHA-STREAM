import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../services/td_player.dart';
import '../services/telegram_account_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';

/// Plays a Telegram account chat's videos in the app's own player: a native
/// Media3 platform view over the TDLib data source, with the chat's videos as
/// the queue (the next one starts when a video ends).
class TelegramPlayerScreen extends StatefulWidget {
  const TelegramPlayerScreen({
    super.key,
    required this.videos,
    required this.startIndex,
  });

  final List<TelegramAccountVideo> videos;
  final int startIndex;

  @override
  State<TelegramPlayerScreen> createState() => _TelegramPlayerScreenState();
}

class _TelegramPlayerScreenState extends State<TelegramPlayerScreen> {
  late int _index;
  bool _viewReady = false;
  bool _resolving = false;
  bool _showControls = true;
  bool _playing = false;
  int _positionMs = 0;
  int _durationMs = 0;
  String? _error;
  Timer? _poll;
  String? _pendingUri;

  String get _profileId => context.read<AppState>().profile.id;

  TelegramAccountVideo get _video => widget.videos[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.startIndex.clamp(0, widget.videos.length - 1);
  }

  @override
  void dispose() {
    _poll?.cancel();
    TdPlayerService.stop();
    super.dispose();
  }

  void _onViewCreated(int id) {
    _viewReady = true;
    final pending = _pendingUri;
    if (pending != null) {
      _pendingUri = null;
      TdPlayerService.load(pending);
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
    } else {
      _open(_index);
    }
  }

  Future<void> _open(int index) async {
    if (index < 0 || index >= widget.videos.length) return;
    setState(() {
      _index = index;
      _resolving = true;
      _error = null;
      _positionMs = 0;
      _durationMs = 0;
    });
    try {
      final video = widget.videos[index];
      final uri = await TelegramAccountService.resolve(_profileId, video.chat, video.message);
      if (!mounted) return;
      if (uri == null) {
        setState(() {
          _resolving = false;
          _error = 'This Telegram video is unavailable.';
        });
        return;
      }
      setState(() => _resolving = false);
      if (!_viewReady) {
        _pendingUri = uri;
        return;
      }
      await TdPlayerService.load(uri);
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _error = error.toString().replaceFirst('NativeBridgeException: ', '');
      });
    }
  }

  Future<void> _tick() async {
    final state = await TdPlayerService.state();
    if (!mounted) return;
    setState(() {
      _positionMs = state.positionMs;
      _durationMs = state.durationMs;
      _playing = !state.paused && !state.ended;
      if (state.error != null) _error = state.error;
    });
    if (state.ended && _index + 1 < widget.videos.length) {
      _poll?.cancel();
      _open(_index + 1);
    }
  }

  Future<void> _toggle() async {
    if (_playing) {
      await TdPlayerService.pause();
    } else {
      await TdPlayerService.play();
    }
    _tick();
  }

  String _clock(int ms) {
    final total = (ms / 1000).floor().clamp(0, 1 << 30);
    final minutes = total ~/ 60;
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final video = _video;
    final progress = _durationMs > 0 ? (_positionMs / _durationMs).clamp(0.0, 1.0) : 0.0;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: AndroidView(
              viewType: 'praha/td-view',
              onPlatformViewCreated: _onViewCreated,
            ),
          ),
          if (_resolving)
            const Center(child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
          if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: GlassCard(
                  padding: const EdgeInsets.all(18),
                  radius: 20,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.error_outline_rounded, color: colors.danger, size: 28),
                      const SizedBox(height: 8),
                      Text(_error!, textAlign: TextAlign.center, style: context.texts.bodySmall),
                      const SizedBox(height: 12),
                      GradientButton(label: 'Retry', icon: Icons.refresh_rounded, height: 40, onTap: () => _open(_index)),
                    ],
                  ),
                ),
              ),
            ),
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _showControls = !_showControls),
            child: const SizedBox.expand(),
          ),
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
                        colors: [Colors.black.withValues(alpha: 0.7), Colors.transparent],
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
                              Text(video.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5, color: Colors.white)),
                              Text('Telegram · ${_index + 1}/${widget.videos.length}', style: context.texts.labelSmall?.copyWith(color: Colors.white70, fontSize: 10.5)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset + 12),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Colors.black.withValues(alpha: 0.82), Colors.transparent],
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Text(_clock(_positionMs), style: context.texts.labelSmall?.copyWith(color: Colors.white70)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                ),
                                child: Slider(
                                  value: progress,
                                  activeColor: colors.accent,
                                  inactiveColor: Colors.white24,
                                  onChanged: _durationMs <= 0
                                      ? null
                                      : (value) {
                                          final target = (value * _durationMs).round();
                                          setState(() => _positionMs = target);
                                          TdPlayerService.seek(target);
                                        },
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(_clock(_durationMs), style: context.texts.labelSmall?.copyWith(color: Colors.white70)),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                              onPressed: _index > 0 ? () { _poll?.cancel(); _open(_index - 1); } : null,
                            ),
                            const SizedBox(width: 12),
                            Pressable(
                              onTap: _resolving ? null : _toggle,
                              child: Container(
                                width: 54,
                                height: 54,
                                decoration: BoxDecoration(color: colors.accent, shape: BoxShape.circle),
                                child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: colors.accentInk, size: 30),
                              ),
                            ),
                            const SizedBox(width: 12),
                            IconButton(
                              icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                              onPressed: _index < widget.videos.length - 1 ? () { _poll?.cancel(); _open(_index + 1); } : null,
                            ),
                          ],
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
