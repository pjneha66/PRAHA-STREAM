import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/media_item.dart';
import '../navigation.dart';
import '../services/jellyfin_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import 'player_screen.dart';

/// Jellyfin — sign in to your own server and play its library with the
/// normal player. The token stays in memory for this session only.
class JellyfinScreen extends StatefulWidget {
  const JellyfinScreen({super.key});

  @override
  State<JellyfinScreen> createState() => _JellyfinScreenState();
}

class _JellyfinScreenState extends State<JellyfinScreen> {
  final JellyfinService _service = JellyfinService();
  final TextEditingController _server = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  JellyfinSession? _session;
  List<JellyfinItem> _items = const [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      final base = prefs.getString('praha3.jellyfin.base');
      final name = prefs.getString('praha3.jellyfin.name');
      if (!mounted) return;
      if (base != null && base.isNotEmpty) _server.text = base;
      if (name != null && name.isNotEmpty) _username.text = name;
    });
  }

  @override
  void dispose() {
    _service.dispose();
    _server.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final base = JellyfinService.normalizeJellyfinUrl(_server.text);
    if (_username.text.trim().isEmpty) {
      setState(() => _error = 'Enter your Jellyfin username.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await _service.signIn(base, _username.text.trim(), _password.text);
      final items = await _service.listItems(session);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('praha3.jellyfin.base', base);
      await prefs.setString('praha3.jellyfin.name', session.name);
      if (!mounted) return;
      setState(() {
        _session = session;
        _items = items;
        _busy = false;
        _password.clear();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is JellyfinException ? error.message : 'Jellyfin could not be reached.';
      });
    }
  }

  Future<void> _signOut() async {
    final session = _session;
    setState(() {
      _session = null;
      _items = const [];
      _error = null;
    });
    if (session != null) {
      try {
        await _service.signOut(session);
      } catch (_) {
        // Session cleanup is best-effort.
      }
    }
  }

  Future<void> _openSeries(JellyfinItem item) async {
    final session = _session;
    if (session == null) return;
    setState(() => _busy = true);
    try {
      final episodes = await _service.listEpisodes(session, item.id);
      if (!mounted) return;
      setState(() => _busy = false);
      if (episodes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That series has no episodes on this server.')));
        return;
      }
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: context.praha.bgSoft,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (sheetContext) => SafeArea(
          top: false,
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.7,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                  child: Align(alignment: Alignment.centerLeft, child: Text(item.name, style: context.texts.titleLarge)),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                    itemCount: episodes.length,
                    separatorBuilder: (_, _) => Divider(color: context.praha.line, height: 1),
                    itemBuilder: (context, index) {
                      final episode = episodes[index];
                      final season = episode.parentIndexNumber;
                      final number = episode.indexNumber;
                      final label = [
                        if (season != null && number != null) 'S$season · E$number',
                        episode.name,
                      ].join(' · ');
                      return ListTile(
                        title: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                        trailing: Icon(Icons.play_circle_fill_rounded, color: context.praha.accent),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          _play(session, episode);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is JellyfinException ? error.message : 'That series could not be loaded.';
      });
    }
  }

  void _play(JellyfinSession session, JellyfinItem item) {
    Navigator.of(context).push(prahaRoute(PlayerScreen(
      queue: [
        PlaybackSource(
          url: JellyfinService.streamUrl(session, item.id),
          mediaTitle: item.name,
          subtitle: 'Jellyfin · ${session.name}',
          sourceName: 'Jellyfin',
          headers: JellyfinService.streamHeaders(session),
          media: MediaItem(
            id: 0,
            type: MediaType.movie,
            title: item.name,
            overview: '',
            posterUrlOverride: '',
            streamTypeOverride: 'jellyfin',
            stremioIdOverride: item.id,
          ),
        ),
      ],
    )));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final session = _session;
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
                        Text('Jellyfin', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          session == null ? 'Your own media server' : '${session.base.replaceFirst(RegExp(r'^https?://'), '')} · ${session.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  if (session != null)
                    GlassIconButton(icon: Icons.logout_rounded, tooltip: 'Sign out', onTap: _signOut),
                ],
              ),
            ),
            Expanded(
              child: session == null ? _buildLogin(colors) : _buildLibrary(colors, session),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogin(PrahaColors colors) {
    InputDecoration input(String label, {String? hint}) => InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 20, PrahaSpace.pageH, 30),
      children: [
        GlassCard(
          padding: const EdgeInsets.all(16),
          radius: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sign in', style: context.texts.titleMedium),
              const SizedBox(height: 6),
              Text('Use an http(s) server URL. The token stays in memory for this session.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
              const SizedBox(height: 14),
              TextField(controller: _server, keyboardType: TextInputType.url, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: input('Server URL', hint: 'http://192.168.1.10:8096')),
              const SizedBox(height: 10),
              TextField(controller: _username, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: input('Username')),
              const SizedBox(height: 10),
              TextField(controller: _password, obscureText: true, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: input('Password')),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
              ],
              const SizedBox(height: 14),
              GradientButton(label: _busy ? 'Connecting…' : 'Connect', icon: Icons.login_rounded, busy: _busy, expand: true, onTap: _busy ? null : _connect),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLibrary(PrahaColors colors, JellyfinSession session) {
    if (_busy && _items.isEmpty) return const Center(child: CircularProgressIndicator(strokeWidth: 2.2));
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EmptyState(
            icon: Icons.video_library_rounded,
            title: 'No titles found',
            message: _error ?? 'This Jellyfin account has no movies or series in its library.',
            action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _connect),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _connect,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = _items[index];
          final isSeries = item.type == 'Series';
          return GlassCard(
            padding: const EdgeInsets.all(12),
            radius: 18,
            onTap: () {
              if (isSeries) {
                _openSeries(item);
              } else {
                _play(session, item);
              }
            },
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(color: colors.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(13)),
                  child: Icon(isSeries ? Icons.live_tv_rounded : Icons.movie_rounded, color: colors.accent, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                      const SizedBox(height: 2),
                      Text(
                        [item.type, if (item.year != null) '${item.year}'].join(' · '),
                        style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                Icon(isSeries ? Icons.chevron_right_rounded : Icons.play_circle_fill_rounded, color: colors.accent),
              ],
            ),
          );
        },
      ),
    );
  }
}
