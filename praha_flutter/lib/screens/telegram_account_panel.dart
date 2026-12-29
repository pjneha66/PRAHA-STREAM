import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../services/native_bridge.dart';
import '../services/telegram_account_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/remote_image.dart';

/// "My Telegram" — sign in with a Telegram API ID/hash through TDLib, browse
/// your chats and their videos and play them with the native TdDataSource
/// player. Port of components/TelegramAccount.tsx.
class TelegramAccountPanel extends StatefulWidget {
  const TelegramAccountPanel({super.key});

  @override
  State<TelegramAccountPanel> createState() => _TelegramAccountPanelState();
}

class _TelegramAccountPanelState extends State<TelegramAccountPanel> {
  final TextEditingController _apiId = TextEditingController();
  final TextEditingController _apiHash = TextEditingController();
  final TextEditingController _input = TextEditingController();
  final TextEditingController _channel = TextEditingController();
  final TextEditingController _search = TextEditingController();

  TelegramAccountState _account = const TelegramAccountState(state: 'starting');
  Timer? _poll;
  bool _loading = false;
  String? _error;
  String _chat = '';
  String _query = '';
  String _cursor = '';
  List<TelegramAccountVideo> _videos = const [];
  String _opening = '';
  int _browseToken = 0;
  String? _profileId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final id = context.watch<AppState>().profile.id;
    if (id != _profileId) {
      _profileId = id;
      _poll?.cancel();
      _account = const TelegramAccountState(state: 'starting');
      _chat = '';
      _videos = const [];
      _cursor = '';
      _refresh();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _apiId.dispose();
    _apiHash.dispose();
    _input.dispose();
    _channel.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final id = _profileId;
    if (id == null) return;
    var state = 'unsupported';
    try {
      final next = await TelegramAccountService.status(id);
      if (!mounted) return;
      state = next.state;
      setState(() => _account = next);
    } catch (_) {
      if (!mounted) return;
      setState(() => _account = const TelegramAccountState(state: 'unsupported'));
    }
    if (mounted && state != 'unsupported' && state != 'otherProfile') {
      _poll?.cancel();
      _poll = Timer(const Duration(milliseconds: 1300), _refresh);
    }
  }

  Future<void> _action(String method, List<String> args) async {
    final id = _profileId;
    if (id == null) return;
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final next = method == 'telegramAccountCredentials' && args.length >= 2
          ? await TelegramAccountService.credentials(id, args[0], args[1])
          : await TelegramAccountService.auth(id, args.first, args.length > 1 ? args[1] : '');
      if (!mounted) return;
      setState(() {
        _account = next;
        _loading = false;
        _input.clear();
        _apiHash.clear();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is NativeBridgeException ? error.message : 'Telegram could not complete this request.';
      });
    }
  }

  Future<void> _browse(String target, {String term = '', String before = ''}) async {
    final id = _profileId;
    if (_loading || id == null || target.isEmpty) return;
    final token = ++_browseToken;
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final page = await TelegramAccountService.videos(id, target.trim(), before: before, search: term);
      if (!mounted || token != _browseToken) return;
      setState(() {
        _chat = target.trim();
        _query = term;
        _cursor = page.before != '0' && page.before != before ? page.before : '';
        if (before.isNotEmpty) {
          final seen = _videos.map((video) => video.message).toSet();
          _videos = [..._videos, ...page.videos.where((video) => !seen.contains(video.message))];
        } else {
          _videos = page.videos;
        }
        _loading = false;
      });
    } catch (error) {
      if (!mounted || token != _browseToken) return;
      setState(() {
        _loading = false;
        _error = error is NativeBridgeException ? error.message : 'Could not load videos for this chat.';
      });
    }
  }

  Future<void> _play(TelegramAccountVideo video) async {
    final id = _profileId;
    if (id == null) return;
    setState(() {
      _error = null;
      _opening = video.message;
    });
    try {
      await TelegramAccountService.play(id, video.chat, video.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error is NativeBridgeException ? error.message : 'Could not open this video.');
    } finally {
      if (mounted) setState(() => _opening = '');
    }
  }

  InputDecoration _inputDecoration(PrahaColors colors, String label) => InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: colors.bgSoft,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
      );

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final state = _account.state;
    final authField = const {
      'phone': 'Phone number with country code',
      'code': 'Telegram login code',
      'password': 'Two-step verification password',
    }[state];

    return ListView(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 34),
      children: [
        GlassCard(
          padding: const EdgeInsets.all(16),
          radius: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.telegram_rounded, color: colors.accent, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Telegram account', style: context.texts.titleMedium?.copyWith(fontSize: 15))),
                  if (_account.busy) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                ],
              ),
              if (_error != null || _account.error != null) ...[
                const SizedBox(height: 8),
                Text(_error ?? _account.error!, style: context.texts.bodySmall?.copyWith(color: colors.danger, fontSize: 12)),
              ],
              const SizedBox(height: 10),
              if (state == 'unsupported')
                Text('Telegram account streaming is available on ARM Android devices.', style: context.texts.bodySmall?.copyWith(color: colors.muted))
              else if (state == 'otherProfile')
                Text('This device’s Telegram session belongs to another PRAHA profile.', style: context.texts.bodySmall?.copyWith(color: colors.muted))
              else if (state == 'starting')
                Text('Connecting to Telegram…', style: context.texts.bodySmall?.copyWith(color: colors.muted))
              else if (state == 'idle') ...[
                Text('Enter your Telegram API credentials from my.telegram.org.', style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 12)),
                const SizedBox(height: 10),
                TextField(controller: _apiId, keyboardType: TextInputType.number, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: _inputDecoration(colors, 'API ID')),
                const SizedBox(height: 10),
                TextField(controller: _apiHash, obscureText: true, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: _inputDecoration(colors, 'API hash')),
                const SizedBox(height: 12),
                GradientButton(
                  label: 'Connect',
                  height: 42,
                  busy: _loading,
                  onTap: _loading
                      ? null
                      : () {
                          final apiId = _apiId.text.trim();
                          final apiHash = _apiHash.text.trim();
                          if (apiId.isEmpty || apiHash.isEmpty) return;
                          _action('telegramAccountCredentials', [apiId, apiHash]);
                        },
                ),
              ] else if (authField != null) ...[
                TextField(
                  controller: _input,
                  obscureText: state == 'password',
                  keyboardType: state == 'phone' ? TextInputType.phone : TextInputType.text,
                  style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                  decoration: _inputDecoration(colors, authField),
                ),
                const SizedBox(height: 12),
                GradientButton(
                  label: 'Continue',
                  height: 42,
                  busy: _loading,
                  onTap: _loading || _account.busy
                      ? null
                      : () {
                          final value = _input.text.trim();
                          if (value.isEmpty) return;
                          _action('telegramAccountAuth', [state, value]);
                        },
                ),
              ] else if (state == 'closed' || state == 'unsupportedLogin')
                GradientButton(
                  label: 'Start phone sign-in again',
                  height: 42,
                  muted: true,
                  onTap: _loading ? null : () => _action('telegramAccountAuth', ['restart']),
                )
              else if (state == 'ready') ...[
                Row(
                  children: [
                    Expanded(
                      child: GradientButton(
                        label: 'Refresh chats',
                        height: 38,
                        muted: true,
                        onTap: _loading ? null : () => _action('telegramAccountAuth', ['refresh']),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GradientButton(
                        label: 'Sign out',
                        height: 38,
                        muted: true,
                        onTap: _loading
                            ? null
                            : () async {
                                setState(() {
                                  _chat = '';
                                  _videos = const [];
                                  _cursor = '';
                                });
                                await _action('telegramAccountAuth', ['signOut']);
                              },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _channel,
                        style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                        decoration: _inputDecoration(colors, 'Public channel · @name'),
                        onSubmitted: (value) => _browse(value),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GradientButton(
                      label: 'Open',
                      height: 42,
                      onTap: _loading
                          ? null
                          : () {
                              final target = _channel.text.trim();
                              if (!RegExp(r'^@?[A-Za-z\d_]{3,64}$').hasMatch(target)) {
                                setState(() => _error = 'Enter a public channel like @name.');
                                return;
                              }
                              _browse(target);
                            },
                    ),
                  ],
                ),
                if (_account.chats.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final chat in _account.chats.take(24))
                        AuroraChip(
                          label: chat.title.isEmpty ? chat.kind : chat.title,
                          selected: _chat == chat.id,
                          onTap: _loading ? null : () => _browse(chat.id),
                        ),
                    ],
                  ),
                ],
                if (_chat.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _search,
                          style: context.texts.bodyMedium?.copyWith(fontSize: 13),
                          decoration: _inputDecoration(colors, 'Search captions and filenames'),
                          onSubmitted: (value) => _browse(_chat, term: value.trim()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GradientButton(
                        label: 'Search',
                        height: 42,
                        muted: true,
                        onTap: _loading ? null : () => _browse(_chat, term: _search.text.trim()),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
        if (state == 'ready' && _chat.isNotEmpty) ...[
          const SizedBox(height: 16),
          if (_videos.isEmpty && !_loading)
            const EmptyState(icon: Icons.video_library_rounded, title: 'No videos', message: 'No videos on this page.')
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.86,
              ),
              itemCount: _videos.length,
              itemBuilder: (context, index) {
                final video = _videos[index];
                return GlassCard(
                  padding: const EdgeInsets.all(10),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: double.infinity,
                            child: (video.poster ?? '').isNotEmpty
                                ? RemoteImage(url: video.poster!, fit: BoxFit.cover, fallbackIcon: Icons.telegram_rounded)
                                : Container(
                                    color: colors.surfaceHigh,
                                    alignment: Alignment.center,
                                    child: Icon(Icons.play_circle_fill_rounded, color: colors.accent, size: 32),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      if (video.duration > 0) ...[
                        const SizedBox(height: 2),
                        Text(video.durationLabel, style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
                      ],
                      const SizedBox(height: 6),
                      GradientButton(
                        label: _opening == video.message ? 'Opening…' : 'Play video',
                        height: 34,
                        busy: _opening == video.message,
                        onTap: _opening.isEmpty ? () => _play(video) : null,
                      ),
                    ],
                  ),
                );
              },
            ),
          if (_cursor.isNotEmpty && _cursor != '0') ...[
            const SizedBox(height: 12),
            GradientButton(
              label: _loading ? 'Loading…' : 'Older videos',
              height: 42,
              muted: true,
              busy: _loading,
              onTap: _loading ? null : () => _browse(_chat, term: _query, before: _cursor),
            ),
          ],
        ],
      ],
    );
  }
}
