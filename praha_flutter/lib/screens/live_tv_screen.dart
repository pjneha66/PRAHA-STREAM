import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/addon.dart';
import '../navigation.dart';
import '../services/app_state.dart';
import '../services/live_smart_channels.dart';
import '../services/m3u_parser.dart';
import '../services/xtream_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'player_screen.dart';

const List<({String label, String url})> _suggestedPlaylists = [
  (label: 'iptv-org · All', url: 'https://iptv-org.github.io/iptv/index.m3u'),
  (label: 'iptv-org · News', url: 'https://iptv-org.github.io/iptv/categories/news.m3u'),
  (label: 'iptv-org · Movies', url: 'https://iptv-org.github.io/iptv/categories/movies.m3u'),
  (label: 'iptv-org · Music', url: 'https://iptv-org.github.io/iptv/categories/music.m3u'),
];

/// Live TV: M3U playlists and Xtream-Codes portals, gathered into one
/// searchable list with favourites and VyseTV-style smart groups (a name and
/// its words, matched against every channel — one entry per stream).
class LiveTvScreen extends StatefulWidget {
  const LiveTvScreen({super.key});

  @override
  State<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends State<LiveTvScreen> {
  final XtreamService _xtream = XtreamService();
  final TextEditingController _search = TextEditingController();
  final List<String> _portalErrors = [];

  List<IptvChannel> _channels = const [];
  bool _loading = false;
  String? _error;
  String _selection = 'all';
  String _lastSignature = '\u0000';
  int _token = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = context.watch<AppState>();
    final signature = [
      app.playlists.join('|'),
      app.xtreamPortals.map((p) => '${p.id}:${p.host}:${p.username}:${p.password}').join('|'),
    ].join('#');
    if (signature != _lastSignature) {
      _lastSignature = signature;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    _xtream.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final urls = app.playlists;
    final portals = app.xtreamPortals;
    final token = ++_token;
    _portalErrors.clear();
    if (urls.isEmpty && portals.isEmpty) {
      if (mounted) {
        setState(() {
          _channels = const [];
          _loading = false;
          _error = null;
          _selection = 'all';
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final client = http.Client();
    try {
      final lists = await Future.wait([
        Future.wait(urls.map((url) async {
          try {
            final response = await client.get(Uri.parse(url)).timeout(const Duration(seconds: 22));
            if (response.statusCode < 200 || response.statusCode >= 300) return <IptvChannel>[];
            return parseM3u(utf8.decode(response.bodyBytes, allowMalformed: true));
          } catch (_) {
            return <IptvChannel>[];
          }
        })),
        Future.wait(portals.map((portal) async {
          try {
            final streams = await _xtream.liveStreams(portal);
            return [
              for (final stream in streams)
                IptvChannel(name: stream.name, url: stream.url, logo: stream.logo, group: stream.group),
            ];
          } catch (error) {
            _portalErrors.add('${portal.displayName}: ${error is XtreamException ? error.message : 'unreachable'}');
            return <IptvChannel>[];
          }
        })),
      ]);
      final seen = <String>{};
      final merged = <IptvChannel>[];
      for (final list in lists.expand((group) => group)) {
        for (final channel in list) {
          if (seen.add(channel.url)) merged.add(channel);
        }
      }
      if (!mounted || token != _token) return;
      setState(() {
        _channels = merged;
        _loading = false;
        if (merged.isEmpty) {
          _error = urls.isEmpty
              ? 'None of your portals could be read.'
              : 'None of your sources could be read. Check the links and try again.';
        }
      });
    } finally {
      client.close();
    }
  }

  List<IptvChannel> _sourceFor(AppState app) {
    final selection = _selection;
    if (selection == 'favorites') return app.favoriteChannels;
    if (selection.startsWith('smart:')) {
      final id = selection.substring(6);
      SmartChannelRule? rule;
      for (final candidate in app.smartRules) {
        if (candidate.id == id) {
          rule = candidate;
          break;
        }
      }
      if (rule == null) return _channels;
      final pool = <IptvChannel>[...app.favoriteChannels, ..._channels];
      return smartGather(rule, pool, (c) => '${c.name} ${c.group}', (c) => c.url);
    }
    if (selection.startsWith('group:')) {
      final group = selection.substring(6);
      return _channels.where((channel) => channel.group == group).toList();
    }
    return _channels;
  }

  List<String> get _groups {
    final counts = <String, int>{};
    for (final channel in _channels) {
      counts[channel.group] = (counts[channel.group] ?? 0) + 1;
    }
    final groups = counts.keys.where((group) => group != 'Ungrouped').toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return groups;
  }

  List<IptvChannel> _visible(AppState app) {
    final query = _search.text.trim().toLowerCase();
    final source = _sourceFor(app);
    if (query.isEmpty) return source;
    return source.where((channel) {
      return channel.name.toLowerCase().contains(query) || channel.group.toLowerCase().contains(query);
    }).toList();
  }

  // ---- Add dialogs -----------------------------------------------------------

  Future<void> _addPlaylistDialog() async {
    final controller = TextEditingController();
    final app = context.read<AppState>();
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
                Text('Add M3U playlist', style: context.texts.titleLarge),
                const SizedBox(height: 6),
                Text('Paste the playlist link — a stream-addressed file with #EXTM3U and channel entries.', style: context.texts.bodySmall),
                const SizedBox(height: 14),
                _DialogField(controller: controller, hint: 'https://example.com/playlist.m3u', autofocus: true),
                const SizedBox(height: 12),
                Text('Popular public lists', style: context.texts.labelMedium?.copyWith(color: colors.mutedDim)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final suggestion in _suggestedPlaylists)
                      AuroraChip(label: suggestion.label, onTap: () => controller.text = suggestion.url),
                  ],
                ),
                const SizedBox(height: 18),
                _DialogActions(
                  saveLabel: 'Add playlist',
                  onSave: () {
                    final value = controller.text.trim();
                    if (value.isEmpty) return;
                    Navigator.of(context).pop(value);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
    controller.dispose();
    if (url != null && url.isNotEmpty) app.addPlaylist(url);
  }

  Future<void> _addPortalDialog() async {
    final name = TextEditingController();
    final host = TextEditingController();
    final username = TextEditingController();
    final password = TextEditingController();
    final app = context.read<AppState>();
    final added = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return Dialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: colors.lineStrong)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Add Xtream portal', style: context.texts.titleLarge),
                const SizedBox(height: 6),
                Text('The host, username and password from your IPTV provider. They stay on this device.', style: context.texts.bodySmall),
                const SizedBox(height: 14),
                _DialogField(controller: name, hint: 'Name (optional)', autofocus: true),
                const SizedBox(height: 10),
                _DialogField(controller: host, hint: 'http://portal.example:8080'),
                const SizedBox(height: 10),
                _DialogField(controller: username, hint: 'Username'),
                const SizedBox(height: 10),
                _DialogField(controller: password, hint: 'Password', obscure: true),
                const SizedBox(height: 18),
                _DialogActions(
                  saveLabel: 'Add portal',
                  onSave: () {
                    if (host.text.trim().isEmpty || username.text.trim().isEmpty) return;
                    Navigator.of(context).pop(true);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
    if (added == true) {
      app.addXtreamPortal(
        name: name.text,
        host: host.text,
        username: username.text,
        password: password.text,
      );
    }
    name.dispose();
    host.dispose();
    username.dispose();
    password.dispose();
  }

  Future<void> _addSmartRuleDialog() async {
    final label = TextEditingController();
    final words = TextEditingController();
    final exclude = TextEditingController();
    final app = context.read<AppState>();
    final added = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return Dialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: colors.lineStrong)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Add smart group', style: context.texts.titleLarge),
                const SizedBox(height: 6),
                Text('A name and the words that gather channels from your playlists and portals. The same name replaces the group.', style: context.texts.bodySmall),
                const SizedBox(height: 14),
                _DialogField(controller: label, hint: 'Group name (e.g. Motorsports)', autofocus: true),
                const SizedBox(height: 10),
                _DialogField(controller: words, hint: 'Words, comma separated (F1, MotoGP, NASCAR)'),
                const SizedBox(height: 10),
                _DialogField(controller: exclude, hint: 'Exclude words (optional)'),
                const SizedBox(height: 18),
                _DialogActions(
                  saveLabel: 'Add group',
                  onSave: () {
                    final name = label.text.trim();
                    final keywords = words.text.split(',').map((w) => w.trim()).where((w) => w.isNotEmpty).toList();
                    if (name.isEmpty || keywords.isEmpty) return;
                    Navigator.of(context).pop(true);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
    if (added == true) {
      final keywords = words.text.split(',').map((w) => w.trim()).where((w) => w.isNotEmpty).toList();
      final excludes = exclude.text.split(',').map((w) => w.trim()).where((w) => w.isNotEmpty).toList();
      app.addSmartRule(label.text, keywords, exclude: excludes);
    }
    label.dispose();
    words.dispose();
    exclude.dispose();
  }

  void _showManageSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ManageSheet(
        onAddPlaylist: _addPlaylistDialog,
        onAddPortal: _addPortalDialog,
        onAddSmart: _addSmartRuleDialog,
      ),
    );
  }

  void _play(IptvChannel channel) {
    Navigator.of(context).push(prahaRoute(PlayerScreen(
      queue: [
        PlaybackSource(url: channel.url, mediaTitle: channel.name, subtitle: channel.group, sourceName: 'Live TV'),
      ],
    )));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final hasSources = app.playlists.isNotEmpty || app.xtreamPortals.isNotEmpty;
    final visible = _visible(app);
    final groups = _groups;
    final selectionValid = _selection == 'all' ||
        _selection == 'favorites' ||
        (_selection.startsWith('smart:') && app.smartRules.any((r) => r.id == _selection.substring(6))) ||
        (_selection.startsWith('group:') && groups.contains(_selection.substring(6)));
    final selection = selectionValid ? _selection : 'all';

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset + 16, PrahaSpace.pageH, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Live TV', style: context.texts.displayLarge?.copyWith(fontSize: 32)),
                    const SizedBox(height: 4),
                    Text(
                      !hasSources
                          ? 'Your playlists, portals and groups.'
                          : _loading
                              ? 'Reading your sources…'
                              : '${_channels.length} channels · ${app.playlists.length} playlist${app.playlists.length == 1 ? '' : 's'} · ${app.xtreamPortals.length} portal${app.xtreamPortals.length == 1 ? '' : 's'}',
                      style: context.texts.bodyMedium,
                    ),
                  ],
                ),
              ),
              if (hasSources) ...[
                GlassIconButton(icon: Icons.tune_rounded, tooltip: 'Sources & groups', onTap: _showManageSheet),
                const SizedBox(width: 8),
                GlassIconButton(icon: Icons.refresh_rounded, tooltip: 'Refresh', onTap: _loading ? null : _load),
              ],
              const SizedBox(width: 8),
              GlassIconButton(icon: Icons.add_rounded, accent: true, tooltip: 'Add playlist', onTap: _addPlaylistDialog),
            ],
          ),
        ),
        Expanded(
          child: !hasSources
              ? EmptyState(
                  icon: Icons.live_tv_rounded,
                  title: 'Bring your own channels',
                  message: 'Add an M3U playlist or an Xtream portal and your channels appear here — grouped, searchable, with favourites and smart groups. Nothing is bundled.',
                  action: Column(
                    children: [
                      GradientButton(label: 'Add M3U playlist', icon: Icons.playlist_play_rounded, onTap: _addPlaylistDialog),
                      const SizedBox(height: 8),
                      GradientButton(label: 'Add Xtream portal', icon: Icons.dns_rounded, muted: true, height: 44, onTap: _addPortalDialog),
                    ],
                  ),
                )
              : _loading && _channels.isEmpty
                  ? ListView.separated(
                      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 20, PrahaSpace.pageH, 120),
                      itemCount: 7,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, _) => const ShimmerBox(height: 68, radius: 20),
                    )
                  : _error != null && _channels.isEmpty
                      ? EmptyState(
                          icon: Icons.cloud_off_rounded,
                          title: 'Sources couldn’t load',
                          message: _portalErrors.isNotEmpty ? _portalErrors.join('\n') : _error!,
                          action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
                        )
                      : Column(
                          children: [
                            if (_portalErrors.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                                child: GlassCard(
                                  padding: const EdgeInsets.all(10),
                                  radius: 14,
                                  child: Row(
                                    children: [
                                      Icon(Icons.warning_amber_rounded, size: 16, color: colors.danger),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(_portalErrors.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.danger, fontSize: 10.5)),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: colors.surface.withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: colors.line),
                                ),
                                child: Row(
                                  children: [
                                    const SizedBox(width: 14),
                                    Icon(Icons.search_rounded, size: 19, color: colors.mutedDim),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: _search,
                                        onChanged: (_) => setState(() {}),
                                        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                                        decoration: InputDecoration(
                                          isDense: true,
                                          border: InputBorder.none,
                                          hintText: 'Search channels',
                                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                                        ),
                                      ),
                                    ),
                                    if (_search.text.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: GlassIconButton(
                                          icon: Icons.close_rounded,
                                          size: 30,
                                          iconSize: 15,
                                          onTap: () {
                                            _search.clear();
                                            setState(() {});
                                          },
                                        ),
                                      )
                                    else
                                      const SizedBox(width: 12),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 38,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                                itemCount: 2 + app.smartRules.length + groups.length,
                                separatorBuilder: (_, _) => const SizedBox(width: 8),
                                itemBuilder: (context, index) {
                                  if (index == 0) {
                                    return AuroraChip(label: 'All', selected: selection == 'all', onTap: () => setState(() => _selection = 'all'));
                                  }
                                  if (index == 1) {
                                    return AuroraChip(
                                      label: 'Favorites',
                                      icon: Icons.favorite_rounded,
                                      selected: selection == 'favorites',
                                      count: app.favoriteChannels.length,
                                      onTap: () => setState(() => _selection = 'favorites'),
                                    );
                                  }
                                  final ruleIndex = index - 2;
                                  if (ruleIndex < app.smartRules.length) {
                                    final rule = app.smartRules[ruleIndex];
                                    return AuroraChip(
                                      label: rule.label,
                                      icon: Icons.auto_awesome_rounded,
                                      selected: selection == 'smart:${rule.id}',
                                      onTap: () => setState(() => _selection = 'smart:${rule.id}'),
                                    );
                                  }
                                  final group = groups[ruleIndex - app.smartRules.length];
                                  return AuroraChip(
                                    label: group,
                                    selected: selection == 'group:$group',
                                    onTap: () => setState(() => _selection = 'group:$group'),
                                  );
                                },
                              ),
                            ),
                            Expanded(
                              child: visible.isEmpty
                                  ? EmptyState(
                                      icon: Icons.tv_off_rounded,
                                      title: selection == 'favorites'
                                          ? 'No favourite channels yet'
                                          : selection.startsWith('smart:')
                                              ? 'Nothing matches this group'
                                              : 'No channels here',
                                      message: selection == 'favorites'
                                          ? 'Tap the heart on a channel and it stays here, above the rest.'
                                          : 'Try another group, clear the search or tap a channel’s heart to keep it.',
                                    )
                                  : ListView.separated(
                                      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 120),
                                      itemCount: visible.length,
                                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                                      itemBuilder: (context, index) {
                                        final channel = visible[index];
                                        final favorite = app.isFavoriteChannel(channel.url);
                                        return Reveal(
                                          index: index > 10 ? 10 : index,
                                          offsetY: 10,
                                          child: GlassCard(
                                            padding: const EdgeInsets.all(10),
                                            radius: 18,
                                            onTap: () => _play(channel),
                                            border: Border.all(color: favorite ? colors.accent.withValues(alpha: 0.35) : colors.line),
                                            child: Row(
                                              children: [
                                                ClipRRect(
                                                  borderRadius: BorderRadius.circular(13),
                                                  child: SizedBox(
                                                    width: 46,
                                                    height: 46,
                                                    child: RemoteImage(url: channel.logo, fallbackIcon: Icons.live_tv_rounded),
                                                  ),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(channel.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                                                      const SizedBox(height: 2),
                                                      Text(channel.group, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
                                                    ],
                                                  ),
                                                ),
                                                Pressable(
                                                  scale: 0.85,
                                                  onTap: () => context.read<AppState>().toggleFavoriteChannel(channel),
                                                  child: Padding(
                                                    padding: const EdgeInsets.all(6),
                                                    child: Icon(
                                                      favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                                      size: 19,
                                                      color: favorite ? colors.accent : colors.mutedDim,
                                                    ),
                                                  ),
                                                ),
                                                Icon(Icons.play_circle_fill_rounded, color: colors.accent, size: 28),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
        ),
      ],
    );
  }
}

class _ManageSheet extends StatelessWidget {
  const _ManageSheet({required this.onAddPlaylist, required this.onAddPortal, required this.onAddSmart});

  final VoidCallback onAddPlaylist;
  final VoidCallback onAddPortal;
  final VoidCallback onAddSmart;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surfaceHigh,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: colors.lineStrong),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 520),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Sources & groups', style: context.texts.titleMedium),
                    const Spacer(),
                    GlassIconButton(icon: Icons.close_rounded, size: 34, iconSize: 16, tooltip: 'Close', onTap: () => Navigator.of(context).maybePop()),
                  ],
                ),
                const SizedBox(height: 14),
                _ManageSection(
                  title: 'M3U playlists',
                  empty: 'No playlists.',
                  addLabel: 'Add M3U playlist',
                  onAdd: () {
                    Navigator.of(context).pop();
                    onAddPlaylist();
                  },
                  children: [
                    for (final url in app.playlists)
                      _ManageRow(
                        title: url,
                        onRemove: () => app.removePlaylist(url),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                _ManageSection(
                  title: 'Xtream portals',
                  empty: 'No portals.',
                  addLabel: 'Add Xtream portal',
                  onAdd: () {
                    Navigator.of(context).pop();
                    onAddPortal();
                  },
                  children: [
                    for (final portal in app.xtreamPortals)
                      _ManageRow(
                        title: '${portal.displayName} · ${portal.baseUrl}',
                        onRemove: () => app.removeXtreamPortal(portal.id),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                _ManageSection(
                  title: 'Smart groups',
                  empty: 'No smart groups. A name and its words gather matching channels everywhere.',
                  addLabel: 'Add smart group',
                  onAdd: () {
                    Navigator.of(context).pop();
                    onAddSmart();
                  },
                  children: [
                    for (final rule in app.smartRules)
                      _ManageRow(
                        title: '${rule.label} · ${rule.keywords.join(', ')}${rule.exclude.isNotEmpty ? ' (not: ${rule.exclude.join(', ')})' : ''}',
                        onRemove: () => app.removeSmartRule(rule.id),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ManageSection extends StatelessWidget {
  const _ManageSection({
    required this.title,
    required this.empty,
    required this.addLabel,
    required this.onAdd,
    required this.children,
  });

  final String title;
  final String empty;
  final String addLabel;
  final VoidCallback onAdd;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(title.toUpperCase(), style: context.texts.labelMedium?.copyWith(color: colors.mutedDim, fontSize: 10.5, letterSpacing: 1.2)),
            const Spacer(),
            Pressable(
              onTap: onAdd,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(addLabel, style: context.texts.labelMedium?.copyWith(color: colors.accent, fontSize: 12)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (children.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(empty, style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5)),
          )
        else
          ...children,
      ],
    );
  }
}

class _ManageRow extends StatelessWidget {
  const _ManageRow({required this.title, required this.onRemove});

  final String title;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.text, fontSize: 12)),
          ),
          GlassIconButton(icon: Icons.delete_outline_rounded, size: 30, iconSize: 15, tooltip: 'Remove', onTap: onRemove),
        ],
      ),
    );
  }
}

class _DialogField extends StatelessWidget {
  const _DialogField({required this.controller, required this.hint, this.autofocus = false, this.obscure = false});

  final TextEditingController controller;
  final String hint;
  final bool autofocus;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Container(
      decoration: BoxDecoration(
        color: colors.bgSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.lineStrong),
      ),
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        obscureText: obscure,
        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          hintText: hint,
          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
        ),
      ),
    );
  }
}

class _DialogActions extends StatelessWidget {
  const _DialogActions({required this.saveLabel, required this.onSave});

  final String saveLabel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Pressable(
          onTap: () => Navigator.of(context).pop(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text('Cancel', style: context.texts.labelLarge?.copyWith(color: colors.muted)),
          ),
        ),
        const SizedBox(width: 8),
        GradientButton(label: saveLabel, height: 44, onTap: onSave),
      ],
    );
  }
}
