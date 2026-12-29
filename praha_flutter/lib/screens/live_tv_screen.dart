import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/addon.dart';
import '../navigation.dart';
import '../services/app_state.dart';
import '../services/m3u_parser.dart';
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

/// Live TV: every M3U playlist the user added is fetched, parsed and shown as a
/// searchable, grouped channel list. Tapping a channel opens the player with a
/// single-source queue.
class LiveTvScreen extends StatefulWidget {
  const LiveTvScreen({super.key});

  @override
  State<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends State<LiveTvScreen> {
  List<IptvChannel> _channels = const [];
  bool _loading = false;
  String? _error;
  String _selectedGroup = 'All';
  final TextEditingController _search = TextEditingController();
  String _lastSignature = '\u0000';
  int _token = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final signature = context.watch<AppState>().playlists.join('|');
    if (signature != _lastSignature) {
      _lastSignature = signature;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final urls = context.read<AppState>().playlists;
    final token = ++_token;
    if (urls.isEmpty) {
      if (mounted) {
        setState(() {
          _channels = const [];
          _loading = false;
          _error = null;
          _selectedGroup = 'All';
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
      final lists = await Future.wait(urls.map((url) async {
        try {
          final response = await client.get(Uri.parse(url)).timeout(const Duration(seconds: 22));
          if (response.statusCode < 200 || response.statusCode >= 300) return <IptvChannel>[];
          return parseM3u(utf8.decode(response.bodyBytes, allowMalformed: true));
        } catch (_) {
          return <IptvChannel>[];
        }
      }));
      final seen = <String>{};
      final merged = <IptvChannel>[];
      for (final list in lists) {
        for (final channel in list) {
          if (seen.add(channel.url)) merged.add(channel);
        }
      }
      if (!mounted || token != _token) return;
      setState(() {
        _channels = merged;
        _loading = false;
        _selectedGroup = 'All';
        if (merged.isEmpty) _error = 'None of your playlists could be read. Check the links and try again.';
      });
    } finally {
      client.close();
    }
  }

  List<String> get _groups {
    final counts = <String, int>{};
    for (final channel in _channels) {
      counts[channel.group] = (counts[channel.group] ?? 0) + 1;
    }
    final groups = counts.keys.where((group) => group != 'Ungrouped').toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return ['All', ...groups];
  }

  List<IptvChannel> get _visible {
    final query = _search.text.trim().toLowerCase();
    return _channels.where((channel) {
      if (_selectedGroup != 'All' && channel.group != _selectedGroup) return false;
      if (query.isEmpty) return true;
      return channel.name.toLowerCase().contains(query) || channel.group.toLowerCase().contains(query);
    }).toList();
  }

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
                Container(
                  decoration: BoxDecoration(
                    color: colors.bgSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.lineStrong),
                  ),
                  child: TextField(
                    controller: controller,
                    autofocus: true,
                    style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      hintText: 'https://example.com/playlist.m3u',
                      hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Popular public lists', style: context.texts.labelMedium?.copyWith(color: colors.mutedDim)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final suggestion in _suggestedPlaylists)
                      AuroraChip(
                        label: suggestion.label,
                        onTap: () => controller.text = suggestion.url,
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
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
                    GradientButton(
                      label: 'Add playlist',
                      height: 44,
                      onTap: () {
                        final value = controller.text.trim();
                        if (value.isEmpty) return;
                        Navigator.of(context).pop(value);
                      },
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
    if (url != null && url.isNotEmpty) {
      app.addPlaylist(url);
    }
  }

  Future<void> _showPlaylistsSheet() async {
    final app = context.read<AppState>();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Your playlists', style: context.texts.titleMedium),
                    const Spacer(),
                    GlassIconButton(icon: Icons.add_rounded, size: 36, iconSize: 18, tooltip: 'Add playlist', onTap: () {
                      Navigator.of(context).pop();
                      _addPlaylistDialog();
                    }),
                  ],
                ),
                const SizedBox(height: 10),
                if (app.playlists.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text('No playlists yet.', style: context.texts.bodySmall),
                  )
                else
                  for (final url in app.playlists)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(url, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.text)),
                          ),
                          GlassIconButton(
                            icon: Icons.delete_outline_rounded,
                            size: 34,
                            iconSize: 17,
                            tooltip: 'Remove',
                            onTap: () {
                              app.removePlaylist(url);
                              Navigator.of(context).pop();
                            },
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        );
      },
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
    final visible = _visible;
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
                      app.playlists.isEmpty
                          ? 'Your playlists, your channels.'
                          : _loading
                              ? 'Reading ${app.playlists.length} playlist${app.playlists.length == 1 ? '' : 's'}…'
                              : '${_channels.length} channels · ${app.playlists.length} playlist${app.playlists.length == 1 ? '' : 's'}',
                      style: context.texts.bodyMedium,
                    ),
                  ],
                ),
              ),
              if (app.playlists.isNotEmpty) ...[
                GlassIconButton(icon: Icons.playlist_play_rounded, tooltip: 'Playlists', onTap: _showPlaylistsSheet),
                const SizedBox(width: 8),
                GlassIconButton(icon: Icons.refresh_rounded, tooltip: 'Refresh', onTap: _loading ? null : _load),
              ],
              const SizedBox(width: 8),
              GlassIconButton(icon: Icons.add_rounded, accent: true, tooltip: 'Add playlist', onTap: _addPlaylistDialog),
            ],
          ),
        ),
        Expanded(
          child: app.playlists.isEmpty
              ? EmptyState(
                  icon: Icons.live_tv_rounded,
                  title: 'Bring your own channels',
                  message: 'Add an M3U or M3U8 playlist link and your channels appear here, grouped and searchable. Nothing is bundled.',
                  action: GradientButton(label: 'Add M3U playlist', icon: Icons.add_rounded, onTap: _addPlaylistDialog),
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
                          title: 'Playlists couldn’t load',
                          message: _error!,
                          action: GradientButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _load),
                        )
                      : Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 0),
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
                                itemCount: _groups.length,
                                separatorBuilder: (_, _) => const SizedBox(width: 8),
                                itemBuilder: (context, index) {
                                  final group = _groups[index];
                                  return AuroraChip(
                                    label: group,
                                    selected: _selectedGroup == group,
                                    onTap: () => setState(() => _selectedGroup = group),
                                  );
                                },
                              ),
                            ),
                            Expanded(
                              child: visible.isEmpty
                                  ? EmptyState(
                                      icon: Icons.tv_off_rounded,
                                      title: 'No channels here',
                                      message: 'Nothing matches this search or group. Try another group.',
                                    )
                                  : ListView.separated(
                                      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 120),
                                      itemCount: visible.length,
                                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                                      itemBuilder: (context, index) {
                                        final channel = visible[index];
                                        return Reveal(
                                          index: index > 10 ? 10 : index,
                                          offsetY: 10,
                                          child: GlassCard(
                                            padding: const EdgeInsets.all(10),
                                            radius: 18,
                                            onTap: () => _play(channel),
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
